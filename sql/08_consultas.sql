-- 08_consultas.sql: 5 consultas analíticas sobre a carga de 07_carga.sql. Roda como postgres.
-- Uso: docker compose exec -T db psql -U postgres -d reservas < sql/08_consultas.sql
-- Em todas, "reserva efetiva" = status ATIVA; mês/dia são sempre no fuso de Fortaleza.
SET search_path = reservas;

-- =====================================================================================
-- 1) Quais salas foram mais ocupadas em cada um dos últimos 3 meses?
-- Recursos: JOIN (reserva x sala), GROUP BY, CTE, window function RANK() OVER (PARTITION BY mes).
-- Leitura: uma linha por sala no top 3 de cada mês; "horas" é o total reservado e "posicao"
-- o ranking dentro do mês (empates dividem a posição, característica do RANK).
-- =====================================================================================
WITH horas_mes AS (
  SELECT date_trunc('month', lower(r.periodo) AT TIME ZONE 'America/Fortaleza')::date AS mes,
         s.codigo,
         round(sum(extract(epoch FROM upper(r.periodo) - lower(r.periodo)) / 3600), 1) AS horas
    FROM reserva r
    JOIN sala s ON s.id = r.sala_id
   WHERE r.status = 'ATIVA'
   GROUP BY 1, s.codigo
), ranqueado AS (
  SELECT *, rank() OVER (PARTITION BY mes ORDER BY horas DESC) AS posicao
    FROM horas_mes
)
SELECT mes, posicao, codigo, horas
  FROM ranqueado
 WHERE posicao <= 3
   AND mes >= date_trunc('month', current_date) - interval '2 months'
 ORDER BY mes, posicao, codigo;

-- =====================================================================================
-- 2) Quem reserva acima da média? (usuários "heavy users")
-- Recursos: JOIN (reserva x usuario), GROUP BY + HAVING, subconsulta escalar (média).
-- Leitura: usuários cuja quantidade de reservas ativas supera a média de todos os usuários
-- que reservaram; "vezes_a_media" mostra o quanto acima. O HAVING filtra grupos (depois do
-- GROUP BY), o que o WHERE não consegue, pois depende do resultado da agregação.
-- =====================================================================================
SELECT u.nome, u.perfil, count(*) AS reservas,
       round(count(*) / (SELECT avg(qtd) FROM (SELECT count(*) AS qtd
                                                 FROM reserva WHERE status = 'ATIVA'
                                                GROUP BY usuario_id) por_usuario), 2) AS vezes_a_media
  FROM reserva r
  JOIN usuario u ON u.id = r.usuario_id
 WHERE r.status = 'ATIVA'
 GROUP BY u.id
HAVING count(*) > (SELECT avg(qtd) FROM (SELECT count(*) AS qtd
                                           FROM reserva WHERE status = 'ATIVA'
                                          GROUP BY usuario_id) por_usuario)
 ORDER BY reservas DESC, u.nome
 LIMIT 10;

-- =====================================================================================
-- 3) Em que dia da semana e faixa de horário a demanda se concentra?
-- Recursos: CTE, GROUP BY, window function SUM() OVER () (participação no total).
-- Leitura: cada linha é um par (dia da semana, hora de início); "pct_do_total" é a fatia
-- das reservas ativas que cai ali. As faixas de maior percentual são o horário de pico.
-- =====================================================================================
WITH por_slot AS (
  SELECT extract(isodow FROM lower(periodo) AT TIME ZONE 'America/Fortaleza')::int AS dow,
         extract(hour   FROM lower(periodo) AT TIME ZONE 'America/Fortaleza')::int AS hora_ini,
         count(*) AS reservas
    FROM reserva
   WHERE status = 'ATIVA'
   GROUP BY 1, 2
)
SELECT (ARRAY['seg','ter','qua','qui','sex','sáb','dom'])[dow] AS dia_semana,
       lpad(hora_ini::text, 2, '0') || 'h' AS inicio,
       reservas,
       round(100.0 * reservas / sum(reservas) OVER (), 1) AS pct_do_total
  FROM por_slot
 ORDER BY reservas DESC
 LIMIT 10;

-- =====================================================================================
-- 4) Quais recursos são mais demandados?
-- Recursos: JOIN de 4 tabelas (reserva, sala, sala_recurso, recurso), GROUP BY + HAVING.
-- Leitura: "reservas" conta quantas reservas ativas aconteceram em salas que têm o recurso
-- (uma reserva conta uma vez por recurso da sala); "salas" é em quantas salas ele existe.
-- Recursos raros com muitas reservas indicam gargalo. O HAVING descarta recursos pouco usados.
-- =====================================================================================
SELECT rc.nome AS recurso,
       count(DISTINCT s.id) AS salas,
       count(*) AS reservas,
       round(sum(extract(epoch FROM upper(r.periodo) - lower(r.periodo)) / 3600)) AS horas
  FROM reserva r
  JOIN sala s          ON s.id = r.sala_id
  JOIN sala_recurso sr ON sr.sala_id = s.id
  JOIN recurso rc      ON rc.id = sr.recurso_id
 WHERE r.status = 'ATIVA'
 GROUP BY rc.id
HAVING count(*) > 1000
 ORDER BY reservas DESC;

-- =====================================================================================
-- 5) Como evolui o volume de reservas mês a mês?
-- Recursos: CTE, GROUP BY, window functions LAG() (mês anterior) e SUM() OVER (acumulado).
-- Leitura: "variacao_pct" compara com o mês anterior (NULL no primeiro mês, que não tem
-- anterior); "acumulado" é o total de reservas desde o início. Meses parciais (o primeiro e
-- o atual) mostram queda ou alta que vem do recorte, não de mudança de comportamento.
-- =====================================================================================
WITH por_mes AS (
  SELECT date_trunc('month', lower(periodo) AT TIME ZONE 'America/Fortaleza')::date AS mes,
         count(*) AS reservas,
         count(*) FILTER (WHERE status = 'CANCELADA') AS canceladas
    FROM reserva
   GROUP BY 1
)
SELECT mes, reservas, canceladas,
       round(100.0 * (reservas - lag(reservas) OVER (ORDER BY mes))
                   / lag(reservas) OVER (ORDER BY mes), 1) AS variacao_pct,
       sum(reservas) OVER (ORDER BY mes) AS acumulado
  FROM por_mes
 ORDER BY mes;
