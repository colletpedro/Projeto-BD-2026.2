-- 00_setup.sql: preparação do cluster/banco. Roda como postgres.

-- btree_gist permite usar "=" (inteiro) e "&&" (range) no mesmo índice GiST,
-- necessário para a constraint EXCLUDE de reservas.
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- Roles são do cluster e sobrevivem ao DROP DATABASE, por isso o IF NOT EXISTS.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reservas_owner') THEN
    CREATE ROLE reservas_owner NOLOGIN;  -- dona dos objetos; ninguém loga com ela
  END IF;
END $$;

-- Tudo do sistema vive neste schema, pertencente à reservas_owner.
CREATE SCHEMA reservas AUTHORIZATION reservas_owner;

-- Horário local do banco (as regras de funcionamento também fixam o fuso explicitamente).
ALTER DATABASE reservas SET timezone TO 'America/Fortaleza';

-- Ninguém além do dono do banco cria objetos no schema public.
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
