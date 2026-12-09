-- Primeiro dia, a partir de daqui a 20 dias, em que a sala S108 (id 8) está totalmente livre.
-- As duas pessoas calculam o mesmo dia: a reserva de A ainda não confirmada não aparece para B.
-- Assim a demonstração pode ser repetida várias vezes sem recriar o banco.
SELECT min(d)::date AS dia
  FROM generate_series(current_date + 20, current_date + 120, interval '1 day') AS d
 WHERE NOT EXISTS (SELECT 1 FROM reservas.v_agenda_dia v WHERE v.sala_id = 8 AND v.dia = d::date) \gset
