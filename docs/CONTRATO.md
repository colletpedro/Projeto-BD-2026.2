# Contrato do projeto

Nomes e assinaturas fixos. Banco, aplicação e documentação seguem este arquivo.
Se algo precisar mudar, muda aqui primeiro.

## Ambiente

- PostgreSQL 16 em Docker (`docker compose up -d`), porta 5433, banco `reservas`.
- Fuso do banco: `America/Fortaleza` (`ALTER DATABASE reservas SET timezone`).
- `./scripts/reset_db.sh` apaga e recria o banco rodando `sql/00_setup.sql` ... `sql/06_seed.sql`
  (com `--carga`, também `sql/07_carga.sql`). Roda como `postgres`, com `-v app_senha=...`.
- Senhas só no `.env` (fora do git). O SQL usa a variável do psql `:'app_senha'`.

## Roles

| Role | Login | Para quê |
|---|---|---|
| `reservas_owner` | não | Dona do schema, tabelas, functions e views. As functions SECURITY DEFINER rodam como ela (nunca como superusuário). |
| `app_reservas` | sim | Usada pela aplicação. Só `USAGE` no schema, `EXECUTE` nas 4 functions públicas e `SELECT` nas views. Nenhum acesso às tabelas. |

Roles são do cluster e sobrevivem ao DROP DATABASE: criar com `DO $$ ... IF NOT EXISTS ... $$`.
Depois de criar o schema e a extensão, os scripts 01 a 04 rodam com `SET ROLE reservas_owner`.

## Schema `reservas`

Tudo fica no schema `reservas`. Functions SECURITY DEFINER com `SET search_path = reservas, pg_temp`.
Extensão `btree_gist` criada em `00_setup.sql` (como postgres).

### Tipos

- `email_t`: DOMAIN de `text` com CHECK de formato (`VALUE ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'`).
- `status_reserva`: ENUM (`'ATIVA'`, `'CANCELADA'`).
- `tipo_sala`: ENUM (`'SALA'`, `'LABORATORIO'`, `'AUDITORIO'`).
- `perfil_usuario`: ENUM (`'ALUNO'`, `'PROFESSOR'`, `'SERVIDOR'`). Só descritivo: não há regra por perfil.

### Tabelas (6)

Todas com PK `id integer GENERATED ALWAYS AS IDENTITY`, exceto `sala_recurso`.

- `usuario(id, nome text NN, email email_t NN UNIQUE, perfil perfil_usuario NN, ativo boolean NN default true, criado_em timestamptz NN default now())`
- `sala(id, codigo text NN UNIQUE, nome text NN, tipo tipo_sala NN, capacidade integer NN CHECK > 0, bloco text NN, ativa boolean NN default true)`
- `recurso(id, nome text NN UNIQUE, descricao text)`
- `sala_recurso(sala_id FK sala ON DELETE CASCADE, recurso_id FK recurso ON DELETE RESTRICT, quantidade integer NN CHECK > 0, PK(sala_id, recurso_id))`
- `reserva(id, sala_id FK sala ON DELETE RESTRICT NN, usuario_id FK usuario ON DELETE RESTRICT NN, periodo tstzrange NN, qtd_participantes integer NN CHECK > 0, finalidade text, status status_reserva NN default 'ATIVA', criada_em timestamptz NN default now(), cancelada_em timestamptz, motivo_cancelamento text)`
  - CHECK `ck_periodo_valido`: `NOT isempty(periodo) AND lower_inc(periodo) AND NOT upper_inc(periodo) AND NOT lower_inf(periodo) AND NOT upper_inf(periodo)` (sempre `[)`).
  - CHECK `ck_cancelamento_coerente`: `(status = 'CANCELADA') = (cancelada_em IS NOT NULL)`.
  - EXCLUDE `sem_conflito`: `USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')`.
- `log_reserva(id, reserva_id FK reserva ON DELETE RESTRICT NN, operacao text NN CHECK IN ('INSERT','UPDATE','CANCELAMENTO'), dados_antigos jsonb, dados_novos jsonb NN, usuario_banco text NN default session_user, registrado_em timestamptz NN default now())`

Justificativas de ON DELETE:
- reserva → sala/usuario: RESTRICT. Reservas são histórico; sala ou usuário com reservas é desativado (`ativa`/`ativo = false`), nunca apagado.
- log_reserva → reserva: RESTRICT. Reservas nunca são apagadas (cancelar muda o status), e a auditoria não pode sumir.
- sala_recurso → sala: CASCADE. O vínculo não tem sentido sem a sala.
- sala_recurso → recurso: RESTRICT. Não se apaga um tipo de recurso ainda instalado em salas.

## Triggers (`02_triggers.sql`)

1. `trg_reserva_regras`: `BEFORE INSERT OR UPDATE ON reserva FOR EACH ROW`, função `fn_reserva_regras()`.
   Só valida quando `NEW.status = 'ATIVA'`. Regras, nesta ordem, cada uma com `RAISE EXCEPTION` claro e `HINT`:
   - sala existe e está ativa; usuário existe e está ativo;
   - `qtd_participantes <= sala.capacidade` (capacidade);
   - duração `<= 4 horas`;
   - horário de funcionamento: início e fim no mesmo dia local (America/Fortaleza), início `>= 08:00`, fim `<= 22:00`;
   - se `lower(periodo) > now()`: trava `SELECT ... FROM usuario WHERE id = NEW.usuario_id FOR NO KEY UPDATE`,
     conta reservas ATIVAS futuras do usuário com `id <> NEW.id`; se já houver 3, erro.
   - A regra "não reservar no passado" NÃO fica aqui (a carga histórica precisa inserir reservas passadas). Fica em `criar_reserva`.
2. `trg_reserva_auditoria`: `AFTER INSERT OR UPDATE ON reserva FOR EACH ROW`, função `fn_reserva_auditoria()`.
   Grava em `log_reserva`: `operacao` = `'INSERT'`, `'CANCELAMENTO'` (OLD.status ATIVA → NEW.status CANCELADA) ou `'UPDATE'`;
   `dados_antigos = to_jsonb(OLD)` (NULL no insert), `dados_novos = to_jsonb(NEW)`, `usuario_banco = session_user`.
   DELETE não é auditado porque não é permitido: nenhuma role tem DELETE e a FK do log impede.

## Functions (`03_functions.sql`)

Todas `SECURITY DEFINER SET search_path = reservas, pg_temp`, `LANGUAGE plpgsql` (ou sql), sem COMMIT dentro.

- `criar_reserva(p_sala_id integer, p_usuario_id integer, p_inicio timestamptz, p_fim timestamptz, p_qtd_participantes integer, p_finalidade text DEFAULT NULL) RETURNS integer`
  Valida parâmetros nulos, `p_inicio < p_fim`, `p_inicio > now()` ("não é possível reservar no passado"), insere com `tstzrange(p_inicio, p_fim, '[)')`, retorna o id.
  Captura `exclusion_violation` e relança: "A sala X já está reservada nesse horário" com HINT mostrando o horário já ocupado.
  Captura `check_violation`/`foreign_key_violation` traduzindo pelo nome da constraint. Erros do trigger passam direto.
- `cancelar_reserva(p_reserva_id integer, p_usuario_id integer, p_motivo text DEFAULT NULL) RETURNS void`
  Trava a reserva (`FOR UPDATE`); erros claros se: não existe, não é do usuário, já cancelada, já começou.
  Faz `UPDATE ... SET status = 'CANCELADA', cancelada_em = now(), motivo_cancelamento = p_motivo`.
- `horas_reservadas(p_sala_id integer, p_mes date) RETURNS numeric` (auxiliar, SEM grant para a app)
  Horas das reservas ATIVAS da sala recortadas ao mês (`periodo * tstzrange(inicio_mes, inicio_mes_seguinte)`).
  Usada pela `taxa_ocupacao` e pela `mv_ocupacao_mensal`: a conta existe num lugar só.
- `taxa_ocupacao(p_sala_id integer, p_mes date) RETURNS numeric(5,2)`
  Percentual (0 a 100). Numerador: `horas_reservadas(sala, mes)`.
  Denominador: `14 horas × dias do mês` (mesma janela 08–22h da regra de funcionamento). `p_mes` pode ser qualquer dia do mês.
  Erro claro se a sala não existe. Pode ser `STABLE`.
- `atualizar_ocupacao() RETURNS void`: `REFRESH MATERIALIZED VIEW CONCURRENTLY mv_ocupacao_mensal`.

## Views (`04_views.sql`)

Views normais (sem security_invoker): rodam com os privilégios da dona, por isso a app lê sem acesso às tabelas.

- `v_salas(sala_id, codigo, nome, tipo, capacidade, bloco, recursos text)`: só salas ativas; `recursos` = `string_agg('2x Projetor', ', ')`.
- `v_agenda_dia(reserva_id, sala_id, sala_codigo, sala_nome, dia date, inicio timestamptz, fim timestamptz, usuario_nome, qtd_participantes, finalidade)`
  Só reservas ATIVAS. `dia = (lower(periodo) AT TIME ZONE 'America/Fortaleza')::date` — EXATAMENTE esta expressão (o índice da fase 2 usa a mesma).
  Uso pela app: `SELECT ... FROM reservas.v_agenda_dia WHERE sala_id = %s AND dia = %s ORDER BY inicio`.
- `v_reservas_usuario(reserva_id, usuario_id, usuario_nome, sala_codigo, sala_nome, inicio, fim, qtd_participantes, status, futura boolean)`.
- `mv_ocupacao_mensal(sala_id, sala_codigo, mes date, horas_reservadas numeric, horas_disponiveis numeric, taxa_ocupacao numeric(5,2), ranking_no_mes integer)`
  Cruza todas as salas × todos os meses entre a primeira e a última reserva (sala sem reserva aparece com 0).
  `taxa_ocupacao` chama a function `taxa_ocupacao(sala_id, mes)` (relatório e function nunca divergem).
  `ranking_no_mes = RANK() OVER (PARTITION BY mes ORDER BY taxa DESC)`. Índice único `(sala_id, mes)` para o REFRESH CONCURRENTLY.

## Permissões (`05_permissions.sql`)

- Cria `app_reservas LOGIN PASSWORD :'app_senha'` (ou ALTER se existir).
- `REVOKE ALL ON ALL TABLES/SEQUENCES IN SCHEMA reservas FROM PUBLIC`; `REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA reservas FROM PUBLIC`
  (revogar só da app não basta: toda role herda de PUBLIC).
- `GRANT USAGE ON SCHEMA reservas TO app_reservas`.
- `GRANT EXECUTE` em `criar_reserva`, `cancelar_reserva`, `taxa_ocupacao`, `atualizar_ocupacao` com a assinatura completa.
- `GRANT SELECT` em `v_salas`, `v_agenda_dia`, `v_reservas_usuario`, `mv_ocupacao_mensal`.
- `REVOKE CONNECT ON DATABASE reservas FROM PUBLIC; GRANT CONNECT ... TO app_reservas`.

## Seed (`06_seed.sql`)

Dados para a demonstração (o enunciado exige salas, alunos e recursos): ~20 salas (salas, laboratórios, 1 auditório, capacidades variadas),
~8 recursos, vínculos sala_recurso, ~60 usuários (maioria ALUNO), e algumas reservas futuras ativas para a agenda não ficar vazia.
Usuário com id 1 = aluno de demonstração com 2 reservas futuras (a 3ª passa, a 4ª esbarra no limite).
Deixe o identity gerar os ids e referencie salas e usuários por código/e-mail nos INSERTs (o aluno de demonstração é o primeiro usuário inserido, logo id 1).

## Aplicação (`app/`)

Python 3 + psycopg 3, SQL escrito à mão, conecta como `app_reservas` lendo `.env`. Menu em terminal com 4 opções + sair:
1. Agenda de uma sala em um dia (lista `v_salas`, pede código da sala e data) → `v_agenda_dia`.
2. Criar reserva → `SELECT reservas.criar_reserva(...)`.
3. Cancelar reserva (mostra `v_reservas_usuario` do usuário antes) → `SELECT reservas.cancelar_reserva(...)`.
4. Relatório de ocupação do mês → `SELECT reservas.atualizar_ocupacao()` e depois `mv_ocupacao_mensal`.
A app não valida conflito, limite nem capacidade: só repassa `e.diag.message_primary` e `e.diag.message_hint`.
