-- 07_carga.sql: carga de ~11 mil reservas passadas. Roda como postgres, depois do seed.
-- Estratégia: GRADE (sala x dia x faixa). Como cada sala tem faixas fixas e disjuntas por dia,
-- nenhum horário colide e não precisamos tentar/descartar sorteios que violariam o EXCLUDE.
-- Os triggers continuam LIGADOS: regras e auditoria rodam em cada linha (1 linha de log por reserva).
-- O limite de 3 reservas não incide porque o trigger só o aplica a reservas futuras.
\timing on
SET search_path = reservas;
SELECT setseed(0.42);  -- mesma sequência de random() a cada execução: resultados reproduzíveis

INSERT INTO reserva (sala_id, usuario_id, periodo, qtd_participantes, finalidade,
                     status, criada_em, cancelada_em, motivo_cancelamento)
WITH usuarios AS (
  SELECT array_agg(id) AS ids FROM usuario WHERE ativo
), salas AS (
  -- peso = probabilidade de a faixa ser usada. O "* 7 % 19" embaralha a ordem para o ranking
  -- de ocupação não seguir o id da sala. Pesos entre ~0,78 e 1,0 (média ~0,89 => > 10 mil linhas).
  SELECT id, capacidade,
         1.0 - 0.012 * ((row_number() OVER (ORDER BY id) * 7) % 19) AS peso
    FROM sala
   WHERE ativa                       -- o trigger rejeita sala inativa
), faixas(hora_ini, hora_fim) AS (   -- todas em 08-22h e <= 4h
  VALUES (8, 10), (10, 12), (13, 15), (15, 17), (18, 21)
), grade AS (
  SELECT s.id AS sala_id, s.capacidade, s.peso, u.ids,
         -- (dia + hora)::timestamp é relógio local; AT TIME ZONE o converte para timestamptz de Fortaleza
         tstzrange((d + f.hora_ini * interval '1 hour')::timestamp AT TIME ZONE 'America/Fortaleza',
                   (d + f.hora_fim * interval '1 hour')::timestamp AT TIME ZONE 'America/Fortaleza', '[)') AS periodo,
         random() AS sorteio_uso,          -- sorteado por linha na lista de colunas; filtrado abaixo
         random() < 0.05 AS cancelada      -- decidido uma vez por linha, usado em status e cancelada_em
    FROM salas s
   CROSS JOIN usuarios u
   CROSS JOIN generate_series(current_date - 130, current_date - 1, interval '1 day') AS d
   CROSS JOIN faixas f
)
SELECT sala_id,
       ids[1 + floor(random() * cardinality(ids))::int],   -- usuário aleatório entre os ativos
       periodo,
       1 + floor(random() * capacidade)::int,              -- 1..capacidade
       'Carga de teste',
       CASE WHEN cancelada THEN 'CANCELADA' ELSE 'ATIVA' END::status_reserva,
       lower(periodo) - interval '7 days',                 -- reservada com uma semana de antecedência
       -- Já insere CANCELADA direto: o trigger ignora status <> 'ATIVA' e o CHECK fica satisfeito
       -- (cancelada_em preenchido). Mais simples que inserir ATIVA e fazer UPDATE depois (dobraria o log).
       CASE WHEN cancelada THEN lower(periodo) - interval '3 days' END,
       CASE WHEN cancelada THEN 'Cancelada na carga' END
  FROM grade
 WHERE sorteio_uso < peso;  -- pula faixas para as salas terem ocupações diferentes
-- (o random() não pode ficar direto num WHERE que só cita "salas": o planejador o empurraria
--  para antes do CROSS JOIN e sortearia uma vez por sala, não por faixa.)

ANALYZE reserva;
REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;

SELECT count(*) AS reservas, count(*) FILTER (WHERE status = 'CANCELADA') AS canceladas FROM reserva;
