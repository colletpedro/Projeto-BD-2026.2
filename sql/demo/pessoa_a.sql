-- Pessoa A (Karen, usuário 11): reserva a S108 das 9h às 11h e SEGURA a transação aberta
-- até você decidir confirmar (COMMIT) ou desistir (ROLLBACK).
\set QUIET on
\set SHOW_CONTEXT never
\pset footer off
\i /sql/demo/escolhe_dia.sql
\echo
\echo 'Pessoa A (Karen) reserva a sala S108 em' :dia 'das 09:00 às 11:00'
BEGIN;
SELECT reservas.criar_reserva(8, 11, :'dia'::timestamp + interval '9 hours',
                              :'dia'::timestamp + interval '11 hours', 10) AS reserva_criada;
\echo 'A reserva foi feita, mas ainda NÃO foi confirmada.'
\echo 'Agora rode a pessoa B no outro terminal e veja que ela fica esperando.'
\echo
\prompt 'Digite C para confirmar ou D para desistir e aperte Enter: ' resposta
SELECT upper(trim(:'resposta')) = 'C' AS confirmar \gset
\if :confirmar
  COMMIT;
  \echo 'Pessoa A CONFIRMOU a reserva.'
\else
  ROLLBACK;
  \echo 'Pessoa A DESISTIU: a reserva dela nunca chegou a existir.'
\endif
