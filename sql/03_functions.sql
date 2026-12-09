-- 03_functions.sql: API pública do banco. Roda como reservas_owner.
-- SECURITY DEFINER: executam com os privilégios da dona, então a app só precisa de EXECUTE.
-- search_path fixo evita que alguém sequestre nomes criando objetos em outro schema.
-- Erros de regra usam o ERRCODE padrão (P0001); a app mostra message e hint.
SET ROLE reservas_owner;
SET search_path = reservas;

-- ===== criar_reserva =====
-- As regras de negócio (capacidade, duração, horário, limite) estão no trigger;
-- aqui só validamos parâmetros, o passado e traduzimos erros de constraint.
CREATE FUNCTION criar_reserva(
  p_sala_id integer, p_usuario_id integer,
  p_inicio timestamptz, p_fim timestamptz,
  p_qtd_participantes integer, p_finalidade text DEFAULT NULL
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = reservas, pg_temp AS $$
DECLARE
  v_id       integer;
  v_codigo   text;
  v_conflito tstzrange;
  v_constr   text;
BEGIN
  IF p_sala_id IS NULL OR p_usuario_id IS NULL OR p_inicio IS NULL
     OR p_fim IS NULL OR p_qtd_participantes IS NULL THEN
    RAISE EXCEPTION 'Sala, usuário, início, fim e participantes são obrigatórios'
      USING HINT = 'Só a finalidade é opcional.';
  END IF;

  IF p_inicio >= p_fim THEN
    RAISE EXCEPTION 'O início deve ser anterior ao fim'
      USING HINT = 'Confira as datas e horários informados.';
  END IF;

  -- Fica aqui (e não no trigger) porque a carga histórica precisa inserir reservas passadas.
  IF p_inicio <= now() THEN
    RAISE EXCEPTION 'Não é possível reservar no passado'
      USING HINT = 'Informe um horário de início futuro.';
  END IF;

  INSERT INTO reserva (sala_id, usuario_id, periodo, qtd_participantes, finalidade)
  VALUES (p_sala_id, p_usuario_id, tstzrange(p_inicio, p_fim, '[)'), p_qtd_participantes, p_finalidade)
  RETURNING id INTO v_id;

  RETURN v_id;

EXCEPTION
  -- Violou sem_conflito: busca a reserva que ocupa o horário para mostrar na dica.
  WHEN exclusion_violation THEN
    SELECT s.codigo, r.periodo INTO v_codigo, v_conflito
      FROM reserva r JOIN sala s ON s.id = r.sala_id
     WHERE r.sala_id = p_sala_id AND r.status = 'ATIVA'
       AND r.periodo && tstzrange(p_inicio, p_fim, '[)')
     LIMIT 1;
    RAISE EXCEPTION 'A sala % já está reservada nesse horário', v_codigo
      USING HINT = format('Horário ocupado: %s a %s. Escolha outro horário.',
                          to_char(lower(v_conflito) AT TIME ZONE 'America/Fortaleza', 'DD/MM/YYYY HH24:MI'),
                          to_char(upper(v_conflito) AT TIME ZONE 'America/Fortaleza', 'HH24:MI'));

  -- Erros de constraint viram mensagens amigáveis, escolhidas pelo nome da constraint.
  -- Erros do trigger têm outro ERRCODE e não caem aqui: passam direto.
  WHEN check_violation OR foreign_key_violation THEN
    GET STACKED DIAGNOSTICS v_constr = CONSTRAINT_NAME;
    RAISE EXCEPTION '%', CASE v_constr
        WHEN 'ck_reserva_qtd'     THEN 'O número de participantes deve ser maior que zero'
        WHEN 'ck_periodo_valido'  THEN 'O período informado é inválido'
        WHEN 'fk_reserva_sala'    THEN 'A sala informada não existe'
        WHEN 'fk_reserva_usuario' THEN 'O usuário informado não existe'
        ELSE 'Dados inválidos (' || coalesce(v_constr, '?') || ')'
      END
      USING HINT = 'Confira os parâmetros informados.';
END $$;

-- ===== cancelar_reserva =====
CREATE FUNCTION cancelar_reserva(
  p_reserva_id integer, p_usuario_id integer, p_motivo text DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = reservas, pg_temp AS $$
DECLARE
  v_reserva reserva%ROWTYPE;
BEGIN
  -- FOR UPDATE: dois cancelamentos simultâneos da mesma reserva se enfileiram.
  SELECT * INTO v_reserva FROM reserva WHERE id = p_reserva_id FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'A reserva % não existe', p_reserva_id
      USING HINT = 'Confira o número da reserva.';
  ELSIF v_reserva.usuario_id IS DISTINCT FROM p_usuario_id THEN
    RAISE EXCEPTION 'A reserva % pertence a outro usuário', p_reserva_id
      USING HINT = 'Só quem fez a reserva pode cancelá-la.';
  ELSIF v_reserva.status = 'CANCELADA' THEN
    RAISE EXCEPTION 'A reserva % já está cancelada', p_reserva_id
      USING HINT = 'Não há nada a fazer.';
  ELSIF lower(v_reserva.periodo) <= now() THEN
    RAISE EXCEPTION 'A reserva % já começou e não pode mais ser cancelada', p_reserva_id
      USING HINT = 'Só é possível cancelar reservas que ainda não iniciaram.';
  END IF;

  UPDATE reserva
     SET status = 'CANCELADA', cancelada_em = now(), motivo_cancelamento = p_motivo
   WHERE id = p_reserva_id;
END $$;

-- ===== horas_reservadas (auxiliar, não exposta à app) =====
-- Horas das reservas ATIVAS da sala dentro do mês. Usada pela taxa_ocupacao e pela
-- materialized view: a conta fica escrita num lugar só, então os dois nunca divergem.
CREATE FUNCTION horas_reservadas(p_sala_id integer, p_mes date) RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = reservas, pg_temp AS $$
  -- O mês como intervalo de tempo no relógio de Fortaleza: [1º dia 00h, 1º dia do mês seguinte 00h).
  WITH mes AS (
    SELECT tstzrange(date_trunc('month', p_mes::timestamp) AT TIME ZONE 'America/Fortaleza',
                     (date_trunc('month', p_mes::timestamp) + interval '1 month') AT TIME ZONE 'America/Fortaleza') AS r
  )
  -- "*" é a interseção de ranges: recorta ao mês a reserva que atravessa a virada.
  SELECT coalesce(sum(extract(epoch FROM upper(res.periodo * mes.r) - lower(res.periodo * mes.r)) / 3600), 0)
    FROM reserva res, mes
   WHERE res.sala_id = p_sala_id AND res.status = 'ATIVA' AND res.periodo && mes.r;
$$;

-- ===== taxa_ocupacao =====
-- Percentual das horas úteis do mês (14h por dia, das 08h às 22h, a mesma janela da
-- regra de funcionamento) em que a sala ficou reservada.
CREATE FUNCTION taxa_ocupacao(p_sala_id integer, p_mes date) RETURNS numeric(5,2)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = reservas, pg_temp AS $$
DECLARE
  v_dias integer;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM sala WHERE id = p_sala_id) THEN
    RAISE EXCEPTION 'A sala % não existe', p_sala_id
      USING HINT = 'Consulte as salas disponíveis em v_salas.';
  END IF;

  -- Dias do mês (28 a 31): p_mes pode ser qualquer dia do mês.
  v_dias := extract(day FROM date_trunc('month', p_mes) + interval '1 month' - interval '1 day');

  RETURN round(100 * horas_reservadas(p_sala_id, p_mes) / (14 * v_dias), 2);
END $$;

-- ===== atualizar_ocupacao =====
-- CONCURRENTLY: o relatório continua legível durante a atualização (exige o índice único da view).
CREATE FUNCTION atualizar_ocupacao() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = reservas, pg_temp AS $$
BEGIN
  REFRESH MATERIALIZED VIEW CONCURRENTLY mv_ocupacao_mensal;
END $$;
