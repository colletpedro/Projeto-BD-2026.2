-- 02_triggers.sql: regras de negócio e auditoria de reserva. Roda como reservas_owner.
SET ROLE reservas_owner;
SET search_path = reservas;

-- ===== Regras de negócio (BEFORE: barra a linha antes de gravar) =====
-- SECURITY DEFINER: lê sala/usuario/reserva como dona, pois a app não tem acesso às tabelas.
-- Erros usam o ERRCODE padrão (P0001), diferente de check/FK/exclusion,
-- para criar_reserva distinguir "erro de regra" (passa direto) de "erro de constraint" (traduz).
CREATE FUNCTION fn_reserva_regras() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = reservas, pg_temp AS $$
DECLARE
  v_sala    sala%ROWTYPE;
  v_ativo   boolean;
  v_ini     timestamp;  -- início/fim como relógio local de Fortaleza
  v_fim     timestamp;
  v_futuras integer;
BEGIN
  -- Reservas canceladas não precisam de validação (e cancelar não pode ser barrado).
  IF NEW.status <> 'ATIVA' THEN
    RETURN NEW;
  END IF;

  -- 1) sala e usuário existem e estão ativos
  SELECT * INTO v_sala FROM sala WHERE id = NEW.sala_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'A sala % não existe', NEW.sala_id
      USING HINT = 'Consulte as salas disponíveis em v_salas.';
  ELSIF NOT v_sala.ativa THEN
    RAISE EXCEPTION 'A sala % está desativada', v_sala.codigo
      USING HINT = 'Escolha uma sala ativa (veja v_salas).';
  END IF;

  SELECT ativo INTO v_ativo FROM usuario WHERE id = NEW.usuario_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'O usuário % não existe', NEW.usuario_id
      USING HINT = 'Confira o identificador do usuário.';
  ELSIF NOT v_ativo THEN
    RAISE EXCEPTION 'O usuário % está inativo', NEW.usuario_id
      USING HINT = 'Usuários inativos não podem reservar salas.';
  END IF;

  -- 2) capacidade
  IF NEW.qtd_participantes > v_sala.capacidade THEN
    RAISE EXCEPTION 'A sala % comporta no máximo % pessoas (pedido: %)',
      v_sala.codigo, v_sala.capacidade, NEW.qtd_participantes
      USING HINT = 'Reduza o número de participantes ou escolha uma sala maior.';
  END IF;

  -- 3) duração máxima
  IF upper(NEW.periodo) - lower(NEW.periodo) > interval '4 hours' THEN
    RAISE EXCEPTION 'A duração máxima de uma reserva é 4 horas (pedido: %)',
      upper(NEW.periodo) - lower(NEW.periodo)
      USING HINT = 'Divida o uso da sala em reservas de até 4 horas.';
  END IF;

  -- 4) horário de funcionamento (08h-22h, mesmo dia), sempre no fuso de Fortaleza
  --    e não no fuso da sessão de quem chamou.
  v_ini := lower(NEW.periodo) AT TIME ZONE 'America/Fortaleza';
  v_fim := upper(NEW.periodo) AT TIME ZONE 'America/Fortaleza';
  IF v_ini::date <> v_fim::date OR v_ini::time < time '08:00' OR v_fim::time > time '22:00' THEN
    RAISE EXCEPTION 'A reserva deve ficar entre 08:00 e 22:00 no mesmo dia (pedido: % a %)',
      to_char(v_ini, 'DD/MM HH24:MI'), to_char(v_fim, 'DD/MM HH24:MI')
      USING HINT = 'As salas funcionam das 08h às 22h.';
  END IF;

  -- 5) limite de 3 reservas futuras ativas por usuário.
  --    Trava a linha do usuário antes de contar: duas reservas simultâneas do mesmo
  --    usuário se enfileiram, e a segunda enxerga a primeira (sem furar o limite).
  --    NO KEY UPDATE não bloqueia o FOR KEY SHARE das FKs, só outras transações iguais.
  IF lower(NEW.periodo) > now() THEN
    PERFORM 1 FROM usuario WHERE id = NEW.usuario_id FOR NO KEY UPDATE;

    SELECT count(*) INTO v_futuras
      FROM reserva
     WHERE usuario_id = NEW.usuario_id
       AND status = 'ATIVA'
       AND lower(periodo) > now()
       AND id <> NEW.id;  -- num UPDATE, não contar a própria linha

    IF v_futuras >= 3 THEN
      RAISE EXCEPTION 'O usuário % já tem 3 reservas futuras ativas', NEW.usuario_id
        USING HINT = 'Cancele uma reserva futura antes de criar outra.';
    END IF;
  END IF;

  RETURN NEW;
END $$;

-- INSERT e UPDATE: um UPDATE que reativa ou troca o usuário/horário não pode furar as regras.
CREATE TRIGGER trg_reserva_regras
  BEFORE INSERT OR UPDATE ON reserva
  FOR EACH ROW EXECUTE FUNCTION fn_reserva_regras();

-- ===== Auditoria (AFTER: só registra o que realmente foi gravado) =====
CREATE FUNCTION fn_reserva_auditoria() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = reservas, pg_temp AS $$
DECLARE
  v_operacao text;
  v_antigos  jsonb;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_operacao := 'INSERT';          -- OLD não existe no INSERT
  ELSIF OLD.status = 'ATIVA' AND NEW.status = 'CANCELADA' THEN
    v_operacao := 'CANCELAMENTO';
    v_antigos  := to_jsonb(OLD);
  ELSE
    v_operacao := 'UPDATE';
    v_antigos  := to_jsonb(OLD);
  END IF;

  -- session_user = quem abriu a conexão (app_reservas); current_user seria sempre
  -- reservas_owner, por causa do SECURITY DEFINER.
  INSERT INTO log_reserva (reserva_id, operacao, dados_antigos, dados_novos, usuario_banco)
  VALUES (NEW.id, v_operacao, v_antigos, to_jsonb(NEW), session_user);

  RETURN NULL;  -- valor ignorado em trigger AFTER
END $$;

CREATE TRIGGER trg_reserva_auditoria
  AFTER INSERT OR UPDATE ON reserva
  FOR EACH ROW EXECUTE FUNCTION fn_reserva_auditoria();
