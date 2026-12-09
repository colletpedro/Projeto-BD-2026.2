-- Pessoa B (Lucas, usuário 12): tenta a mesma sala, das 10h às 12h (sobrepõe a de A).
-- Se A ainda não decidiu, este comando fica parado esperando.
\set QUIET on
\set SHOW_CONTEXT never
\pset footer off
\i /sql/demo/escolhe_dia.sql
\echo
\echo 'Pessoa B (Lucas) tenta reservar a sala S108 em' :dia 'das 10:00 às 12:00'
\echo 'Esperando a resposta do banco...'
\timing on
SELECT reservas.criar_reserva(8, 12, :'dia'::timestamp + interval '10 hours',
                              :'dia'::timestamp + interval '12 hours', 10) AS reserva_criada;
