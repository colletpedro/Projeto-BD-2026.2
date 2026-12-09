-- 09_indices.sql: 2 índices B-tree. NÃO faz parte do reset_db.sh (para mostrar o "antes" ao vivo).
-- Aplicar: docker compose exec -T db psql -U postgres -d reservas < sql/09_indices.sql
-- Remover: DROP INDEX reservas.idx_reserva_sala_dia, reservas.idx_reserva_usuario_futuras;
SET search_path = reservas;

-- Agenda de uma sala em um dia (v_agenda_dia WHERE sala_id = X AND dia = Y).
-- A expressão é IDÊNTICA à coluna "dia" da view, senão o planejador não a reconhece.
-- O GiST do EXCLUDE (sala_id, periodo) já filtra por sala, mas não por dia: ele lê as
-- ~600 reservas da sala e descarta quase todas. Aqui a busca cai direto nas ~5 do dia.
CREATE INDEX idx_reserva_sala_dia ON reserva
  (sala_id, ((lower(periodo) AT TIME ZONE 'America/Fortaleza')::date))
  WHERE status = 'ATIVA';   -- a view só mostra ATIVA; índice menor (canceladas ficam fora)

-- Reservas ativas de um usuário (contagem do limite de 3 no trigger e telas "minhas reservas").
-- Parcial: só ATIVA, que é o que o trigger conta. A coluna usuario_id também não tinha
-- índice algum (FK não cria índice automaticamente no PostgreSQL).
CREATE INDEX idx_reserva_usuario_futuras ON reserva (usuario_id, lower(periodo))
  WHERE status = 'ATIVA';

ANALYZE reserva;
