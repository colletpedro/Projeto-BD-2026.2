-- 05_permissions.sql: privilégios mínimos. Roda como postgres (com -v app_senha=...).

-- Cria a role da aplicação, ou só troca a senha se já existir (roles sobrevivem ao DROP DATABASE).
-- Variáveis do psql não são expandidas dentro de DO $$, por isso montamos o comando
-- com format() num SELECT e o \gexec o executa. %L coloca a senha entre aspas com segurança.
SELECT format('%s ROLE app_reservas LOGIN PASSWORD %L',
              CASE WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_reservas')
                   THEN 'ALTER' ELSE 'CREATE' END,
              :'app_senha') \gexec

-- Tudo vem liberado para PUBLIC por padrão (toda role herda dele), então revogamos de lá.
REVOKE ALL ON ALL TABLES    IN SCHEMA reservas FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA reservas FROM PUBLIC;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA reservas FROM PUBLIC;

-- Functions futuras da dona também nascem sem EXECUTE para PUBLIC.
ALTER DEFAULT PRIVILEGES FOR ROLE reservas_owner REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

-- Banco: só quem for autorizado conecta.
REVOKE CONNECT ON DATABASE reservas FROM PUBLIC;
GRANT  CONNECT ON DATABASE reservas TO app_reservas;

-- App: entra no schema, chama as 4 functions e lê as views. Nenhuma tabela.
GRANT USAGE ON SCHEMA reservas TO app_reservas;
GRANT EXECUTE ON FUNCTION
  reservas.criar_reserva(integer, integer, timestamptz, timestamptz, integer, text),
  reservas.cancelar_reserva(integer, integer, text),
  reservas.taxa_ocupacao(integer, date),
  reservas.atualizar_ocupacao()
TO app_reservas;
GRANT SELECT ON reservas.v_salas, reservas.v_agenda_dia,
                reservas.v_reservas_usuario, reservas.mv_ocupacao_mensal
TO app_reservas;
