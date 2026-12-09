-- Roda conectado como app_reservas: o que a aplicação pode e o que não pode fazer.
\set QUIET on
\set SHOW_CONTEXT never
\pset footer off
\echo
\echo '1) Ler a tabela de reservas diretamente (esperado: permission denied)'
SELECT * FROM reservas.reserva LIMIT 1;
\echo
\echo '2) Gravar uma reserva direto na tabela, sem passar pela função (esperado: permission denied)'
INSERT INTO reservas.reserva (sala_id, usuario_id, periodo, qtd_participantes)
VALUES (1, 1, tstzrange(now() + interval '1 day', now() + interval '1 day 1 hour'), 5);
\echo
\echo '3) Ler o log de auditoria (esperado: permission denied)'
SELECT * FROM reservas.log_reserva LIMIT 1;
\echo
\echo '4) Ler pela view, que é o caminho permitido (esperado: funciona)'
SELECT count(*) AS reservas_ativas_visiveis FROM reservas.v_agenda_dia;
