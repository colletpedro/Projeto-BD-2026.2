-- testes_regras.sql: demonstra as regras de negócio. Roda CONECTADO COMO app_reservas.
-- Cada bloco anuncia o resultado esperado; os erros esperados aparecem como ERROR/HINT
-- e o script segue em frente (sem ON_ERROR_STOP). Este script NÃO desfaz o que cria:
-- use scripts/testar.sh, que recria o banco antes (a regra dos 3 futuros dependeria do estado).
\set ON_ERROR_STOP off
\set SHOW_CONTEXT never
\pset pager off

-- Dados de apoio: ids vêm das views (a app não lê tabelas). Usuário 1 = aluno demo (2 reservas futuras),
-- usuário 2 = outro aluno. "dia" = meia-noite de daqui a 30 dias, livre no seed.
SELECT sala_id AS lab FROM reservas.v_salas WHERE codigo = 'LAB-INF1' \gset
SELECT sala_id AS s106 FROM reservas.v_salas WHERE codigo = 'S106' \gset
SELECT date_trunc('day', now()) + interval '30 days' AS dia \gset

\echo
\echo '=== 1. Reserva válida (usuário 1, LAB-INF1, 09-11h, 20 pessoas): deve retornar um id ==='
SELECT reservas.criar_reserva(:lab, 1, :'dia'::timestamptz + interval '9 hours',
                              :'dia'::timestamptz + interval '11 hours', 20, 'Teste: reserva válida') AS id_ok \gset
SELECT :id_ok AS reserva_criada;

\echo
\echo '=== 2. Conflito de horário (usuário 2, mesma sala, 10-12h): ESPERADO erro "já está reservada" ==='
SELECT reservas.criar_reserva(:lab, 2, :'dia'::timestamptz + interval '10 hours',
                              :'dia'::timestamptz + interval '12 hours', 10);

\echo
\echo '=== 2b. Reserva colada (usuário 2, 11-12h): fim é exclusivo, então NÃO conflita (deve passar) ==='
SELECT reservas.criar_reserva(:lab, 2, :'dia'::timestamptz + interval '11 hours',
                              :'dia'::timestamptz + interval '12 hours', 10) AS id_colada;

\echo
\echo '=== 3. Capacidade excedida (31 pessoas em sala de 30): ESPERADO erro de capacidade ==='
SELECT reservas.criar_reserva(:lab, 2, :'dia'::timestamptz + interval '14 hours',
                              :'dia'::timestamptz + interval '16 hours', 31);

\echo
\echo '=== 4. Duração maior que 4h (09-14h = 5h): ESPERADO erro de duração ==='
SELECT reservas.criar_reserva(:s106, 2, :'dia'::timestamptz + interval '9 hours',
                              :'dia'::timestamptz + interval '14 hours', 20);

\echo
\echo '=== 5. Fora do horário: 07-09h e 21-23h: ESPERADO dois erros de funcionamento ==='
SELECT reservas.criar_reserva(:s106, 2, :'dia'::timestamptz + interval '7 hours',
                              :'dia'::timestamptz + interval '9 hours', 20);
SELECT reservas.criar_reserva(:s106, 2, :'dia'::timestamptz + interval '21 hours',
                              :'dia'::timestamptz + interval '23 hours', 20);

\echo
\echo '=== 6. Reserva no passado (ontem 10-12h): ESPERADO erro "no passado" ==='
SELECT reservas.criar_reserva(:s106, 2, date_trunc('day', now()) - interval '14 hours',
                              date_trunc('day', now()) - interval '12 hours', 20);

\echo
\echo '=== 7. Limite de 3 futuras: usuário 1 tem 3 (2 do seed + a do teste 1). A 4ª: ESPERADO erro ==='
SELECT reservas.criar_reserva(:s106, 1, :'dia'::timestamptz + interval '15 hours',
                              :'dia'::timestamptz + interval '17 hours', 20);

\echo
\echo '=== 8. Cancelar reserva de outro usuário (usuário 2 cancela a do usuário 1): ESPERADO erro ==='
SELECT reservas.cancelar_reserva(:id_ok, 2, 'tentativa indevida');

\echo
\echo '=== 9. Cancelamento pelo dono (usuário 1): deve funcionar ==='
SELECT reservas.cancelar_reserva(:id_ok, 1, 'Teste: cancelamento');
SELECT reserva_id, sala_codigo, status, futura FROM reservas.v_reservas_usuario WHERE reserva_id = :id_ok;

\echo
\echo '=== 10. Cancelar de novo: ESPERADO erro "já está cancelada" ==='
SELECT reservas.cancelar_reserva(:id_ok, 1);

\echo
\echo '=== 11. Reservar o MESMO horário depois do cancelamento: deve funcionar (cancelada sai da EXCLUDE) ==='
SELECT reservas.criar_reserva(:lab, 1, :'dia'::timestamptz + interval '9 hours',
                              :'dia'::timestamptz + interval '11 hours', 20, 'Teste: horário liberado') AS id_novo;

\echo
\echo '=== 12. Acesso direto às tabelas: ESPERADO "permission denied" nos três ==='
SELECT * FROM reservas.reserva;
INSERT INTO reservas.reserva (sala_id, usuario_id, periodo, qtd_participantes)
VALUES (1, 1, tstzrange(now() + interval '60 days', now() + interval '60 days 1 hour'), 5);
SELECT * FROM reservas.log_reserva;

\echo
\echo '=== 13. Resumo: reservas do usuário 1 pela view (as operações acima geraram log; confira em tests/verifica_log.sql) ==='
SELECT reserva_id, sala_codigo, to_char(inicio, 'DD/MM HH24:MI') AS inicio, status, futura
  FROM reservas.v_reservas_usuario WHERE usuario_id = 1 ORDER BY inicio;
