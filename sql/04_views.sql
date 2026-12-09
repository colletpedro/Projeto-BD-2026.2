-- 04_views.sql: leitura para a aplicação. Roda como reservas_owner.
-- Views comuns rodam com os privilégios da dona: a app lê sem ter acesso às tabelas.
SET ROLE reservas_owner;
SET search_path = reservas;

-- Salas ativas com seus recursos numa linha só ("2x Projetor, 1x Quadro branco").
CREATE VIEW v_salas AS
SELECT s.id AS sala_id, s.codigo, s.nome, s.tipo, s.capacidade, s.bloco,
       string_agg(sr.quantidade || 'x ' || r.nome, ', ' ORDER BY r.nome) AS recursos
  FROM sala s
  LEFT JOIN sala_recurso sr ON sr.sala_id = s.id   -- LEFT: sala sem recurso também aparece
  LEFT JOIN recurso r       ON r.id = sr.recurso_id
 WHERE s.ativa
 GROUP BY s.id;

-- Agenda das reservas ativas. A expressão de "dia" é a mesma usada pelo índice da fase 2.
CREATE VIEW v_agenda_dia AS
SELECT r.id AS reserva_id, s.id AS sala_id, s.codigo AS sala_codigo, s.nome AS sala_nome,
       (lower(r.periodo) AT TIME ZONE 'America/Fortaleza')::date AS dia,
       lower(r.periodo) AS inicio, upper(r.periodo) AS fim,
       u.nome AS usuario_nome, r.qtd_participantes, r.finalidade
  FROM reserva r
  JOIN sala s    ON s.id = r.sala_id
  JOIN usuario u ON u.id = r.usuario_id
 WHERE r.status = 'ATIVA';

-- Todas as reservas de cada usuário (a app filtra por usuario_id).
CREATE VIEW v_reservas_usuario AS
SELECT r.id AS reserva_id, u.id AS usuario_id, u.nome AS usuario_nome,
       s.codigo AS sala_codigo, s.nome AS sala_nome,
       lower(r.periodo) AS inicio, upper(r.periodo) AS fim,
       r.qtd_participantes, r.status,
       (r.status = 'ATIVA' AND lower(r.periodo) > now()) AS futura
  FROM reserva r
  JOIN sala s    ON s.id = r.sala_id
  JOIN usuario u ON u.id = r.usuario_id;

-- Relatório pré-calculado: todas as salas x todos os meses entre a primeira e a última reserva.
-- Sem reservas, usa o mês atual como único mês (a view nasce sem erro).
CREATE MATERIALIZED VIEW mv_ocupacao_mensal AS
WITH limites AS (
  SELECT date_trunc('month', coalesce(min(lower(periodo)), now()) AT TIME ZONE 'America/Fortaleza') AS primeiro,
         date_trunc('month', coalesce(max(lower(periodo)), now()) AT TIME ZONE 'America/Fortaleza') AS ultimo
    FROM reserva
), meses AS (
  SELECT m::date AS mes
    FROM limites, generate_series(primeiro, ultimo, interval '1 month') m
), base AS (
  -- Cruza todas as salas com todos os meses: sala sem reserva aparece com 0%.
  -- Horas e taxa vêm das mesmas functions que a app usa: relatório e function não divergem.
  SELECT s.id AS sala_id, s.codigo AS sala_codigo, m.mes,
         horas_reservadas(s.id, m.mes) AS horas_reservadas,
         14 * extract(day FROM m.mes + interval '1 month' - interval '1 day') AS horas_disponiveis,
         taxa_ocupacao(s.id, m.mes) AS taxa_ocupacao
    FROM sala s CROSS JOIN meses m
)
SELECT sala_id, sala_codigo, mes, round(horas_reservadas, 2) AS horas_reservadas,
       horas_disponiveis, taxa_ocupacao,
       rank() OVER (PARTITION BY mes ORDER BY taxa_ocupacao DESC)::integer AS ranking_no_mes
  FROM base;

-- Obrigatório para REFRESH MATERIALIZED VIEW CONCURRENTLY.
CREATE UNIQUE INDEX uq_mv_ocupacao_sala_mes ON mv_ocupacao_mensal (sala_id, mes);
