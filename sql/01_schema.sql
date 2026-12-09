-- 01_schema.sql: tipos e tabelas. Roda como reservas_owner, no schema reservas.
SET ROLE reservas_owner;
SET search_path = reservas;

-- ===== Tipos =====
CREATE DOMAIN email_t AS text
  CONSTRAINT ck_email_formato CHECK (VALUE ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$');

CREATE TYPE status_reserva AS ENUM ('ATIVA', 'CANCELADA');
CREATE TYPE tipo_sala      AS ENUM ('SALA', 'LABORATORIO', 'AUDITORIO');
CREATE TYPE perfil_usuario AS ENUM ('ALUNO', 'PROFESSOR', 'SERVIDOR');  -- só descritivo

-- ===== Tabelas =====
CREATE TABLE usuario (
  id        integer GENERATED ALWAYS AS IDENTITY,
  nome      text           NOT NULL,
  email     email_t        NOT NULL,
  perfil    perfil_usuario NOT NULL,
  ativo     boolean        NOT NULL DEFAULT true,
  criado_em timestamptz    NOT NULL DEFAULT now(),
  CONSTRAINT pk_usuario       PRIMARY KEY (id),
  CONSTRAINT uq_usuario_email UNIQUE (email)
);

CREATE TABLE sala (
  id         integer GENERATED ALWAYS AS IDENTITY,
  codigo     text      NOT NULL,
  nome       text      NOT NULL,
  tipo       tipo_sala NOT NULL,
  capacidade integer   NOT NULL,
  bloco      text      NOT NULL,
  ativa      boolean   NOT NULL DEFAULT true,
  CONSTRAINT pk_sala            PRIMARY KEY (id),
  CONSTRAINT uq_sala_codigo     UNIQUE (codigo),
  CONSTRAINT ck_sala_capacidade CHECK (capacidade > 0)
);

CREATE TABLE recurso (
  id        integer GENERATED ALWAYS AS IDENTITY,
  nome      text NOT NULL,
  descricao text,
  CONSTRAINT pk_recurso    PRIMARY KEY (id),
  CONSTRAINT uq_recurso_nome UNIQUE (nome)
);

-- Tabela associativa N:N. Apagar a sala leva os vínculos junto (CASCADE);
-- um recurso ainda instalado em alguma sala não pode ser apagado (RESTRICT).
CREATE TABLE sala_recurso (
  sala_id    integer NOT NULL,
  recurso_id integer NOT NULL,
  quantidade integer NOT NULL,
  CONSTRAINT pk_sala_recurso            PRIMARY KEY (sala_id, recurso_id),
  CONSTRAINT fk_sala_recurso_sala       FOREIGN KEY (sala_id)    REFERENCES sala (id)    ON DELETE CASCADE,
  CONSTRAINT fk_sala_recurso_recurso    FOREIGN KEY (recurso_id) REFERENCES recurso (id) ON DELETE RESTRICT,
  CONSTRAINT ck_sala_recurso_quantidade CHECK (quantidade > 0)
);

-- Reservas são histórico: sala/usuário com reservas não podem ser apagados (RESTRICT).
CREATE TABLE reserva (
  id                   integer GENERATED ALWAYS AS IDENTITY,
  sala_id              integer        NOT NULL,
  usuario_id           integer        NOT NULL,
  periodo              tstzrange      NOT NULL,
  qtd_participantes    integer        NOT NULL,
  finalidade           text,
  status               status_reserva NOT NULL DEFAULT 'ATIVA',
  criada_em            timestamptz    NOT NULL DEFAULT now(),
  cancelada_em         timestamptz,
  motivo_cancelamento  text,
  CONSTRAINT pk_reserva         PRIMARY KEY (id),
  CONSTRAINT fk_reserva_sala    FOREIGN KEY (sala_id)    REFERENCES sala (id)    ON DELETE RESTRICT,
  CONSTRAINT fk_reserva_usuario FOREIGN KEY (usuario_id) REFERENCES usuario (id) ON DELETE RESTRICT,
  CONSTRAINT ck_reserva_qtd     CHECK (qtd_participantes > 0),
  -- Período sempre finito e no formato [inicio, fim): o fim é exclusivo,
  -- então uma reserva 10-12h e outra 12-14h não conflitam.
  CONSTRAINT ck_periodo_valido  CHECK (NOT isempty(periodo) AND lower_inc(periodo) AND NOT upper_inc(periodo)
                                       AND NOT lower_inf(periodo) AND NOT upper_inf(periodo)),
  -- Cancelada se, e somente se, tiver data de cancelamento.
  CONSTRAINT ck_cancelamento_coerente CHECK ((status = 'CANCELADA') = (cancelada_em IS NOT NULL)),
  -- Anti-conflito garantido pelo banco, mesmo com acessos concorrentes:
  -- na mesma sala, dois períodos ATIVOS não podem se sobrepor (&&).
  -- Reservas canceladas ficam fora (WHERE), liberando o horário.
  CONSTRAINT sem_conflito EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')
);

-- Auditoria: cada INSERT/UPDATE em reserva gera uma linha aqui (ver trigger).
CREATE TABLE log_reserva (
  id             integer GENERATED ALWAYS AS IDENTITY,
  reserva_id     integer     NOT NULL,
  operacao       text        NOT NULL,
  dados_antigos  jsonb,
  dados_novos    jsonb       NOT NULL,
  usuario_banco  text        NOT NULL DEFAULT session_user,
  registrado_em  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT pk_log_reserva         PRIMARY KEY (id),
  CONSTRAINT fk_log_reserva_reserva FOREIGN KEY (reserva_id) REFERENCES reserva (id) ON DELETE RESTRICT,
  CONSTRAINT ck_log_operacao        CHECK (operacao IN ('INSERT', 'UPDATE', 'CANCELAMENTO'))
);
