-- Roda como administrador: o que a role da aplicação tem de permissão, e o log de auditoria.
\set QUIET on
\pset footer off
\echo
\echo '5) Permissões da app_reservas: só EXECUTE nas funções públicas e SELECT nas views'
SELECT p.proname AS funcao, has_function_privilege('app_reservas', p.oid, 'EXECUTE') AS pode_executar
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = 'reservas' ORDER BY 2 DESC, 1;
SELECT c.relname AS objeto,
       CASE c.relkind WHEN 'r' THEN 'tabela' WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized view' END AS tipo,
       has_table_privilege('app_reservas', c.oid, 'SELECT') AS pode_ler
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = 'reservas' AND c.relkind IN ('r', 'v', 'm') ORDER BY 3 DESC, 2, 1;
\echo '6) Últimas operações registradas no log (quem conectou = usuario_banco)'
SELECT id, reserva_id, operacao, usuario_banco, to_char(registrado_em, 'DD/MM HH24:MI:SS') AS quando
  FROM reservas.log_reserva ORDER BY id DESC LIMIT 6;
