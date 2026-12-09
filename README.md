# Sistema de Reserva de Salas e Laboratórios

Trabalho de Banco de Dados 2026.2. A aplicação é só uma casca em terminal: **toda regra de negócio está no PostgreSQL**
(constraints, triggers, functions, views e permissões). A app não valida conflito, limite, capacidade, duração nem horário.

## Como rodar

Requisitos: Docker e Python 3.10 a 3.13 (versões com pacote pronto do `psycopg[binary]`; com `uv`: `uv venv --python 3.13 .venv`).

```bash
cp .env.example .env               # troque as duas senhas
./scripts/reset_db.sh --carga      # sobe o Postgres 16, cria tudo e carrega ~11 mil reservas
python3 -m venv .venv && .venv/bin/pip install -r app/requirements.txt
cd app && ../.venv/bin/python main.py
```

| Script | O que faz |
|---|---|
| `scripts/reset_db.sh [--carga]` | Apaga e recria o banco rodando `sql/00` a `sql/06` (e `07` com `--carga`). |
| `scripts/testar.sh` | Recria o banco e testa cada regra conectado como `app_reservas`; depois confere a auditoria. |
| `scripts/explain.sh` | EXPLAIN ANALYZE sem índices, cria os índices, EXPLAIN de novo. Salva em `docs/evidencias/`. |
| `scripts/concorrencia.sh` | Duas sessões simultâneas disputando o mesmo horário (COMMIT, ROLLBACK e mesmo usuário). |
| `scripts/pessoa.sh A` / `B` | A mesma disputa ao vivo, uma pessoa em cada terminal; A escolhe confirmar ou desistir. |
| `scripts/seguranca.sh` | Mostra o que a role da aplicação pode e não pode fazer, e as últimas linhas do log. |

## Regras de negócio (todas no banco)

| Regra | Onde |
|---|---|
| Sem sobreposição na mesma sala | `EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')` |
| Capacidade da sala | trigger `trg_reserva_regras` |
| Duração máxima de 4 horas | trigger `trg_reserva_regras` |
| Funcionamento das 08h às 22h, no mesmo dia | trigger `trg_reserva_regras` |
| No máximo 3 reservas futuras ativas por usuário (com trava) | trigger `trg_reserva_regras` |
| Não reservar no passado | `criar_reserva` (a carga histórica insere reservas passadas) |
| Só o dono cancela, e só antes de começar | `cancelar_reserva` |

## Mapa: requisito do enunciado → entrega

| Requisito | Onde está |
|---|---|
| 3.1 Mínimo 5 tabelas (6) | `sql/01_schema.sql` |
| 3.1 DER conceitual e lógico, 3FN | `docs/modelagem.md` |
| 3.2 PK, FK com ON DELETE justificado, UNIQUE, NOT NULL, CHECK | `sql/01_schema.sql`, justificativas em `docs/modelagem.md` §4 |
| 3.2 DOMAIN e ENUM | `email_t`, `status_reserva`, `tipo_sala`, `perfil_usuario` em `sql/01_schema.sql` |
| 3.2 EXCLUDE USING gist + tstzrange | constraint `sem_conflito` em `sql/01_schema.sql` |
| 3.3 Trigger de auditoria | `trg_reserva_auditoria` em `sql/02_triggers.sql` |
| 3.3 Trigger de regra de negócio | `trg_reserva_regras` em `sql/02_triggers.sql` |
| 3.3 `criar_reserva` e `taxa_ocupacao` | `sql/03_functions.sql` (+ `cancelar_reserva`, `atualizar_ocupacao`) |
| 3.3 RAISE EXCEPTION com mensagens claras | triggers e functions (mensagem + HINT); a app só repassa |
| 3.4 `v_agenda_dia`, `v_reservas_usuario`, materialized view | `sql/04_views.sql` (`mv_ocupacao_mensal`) |
| 3.4 5 consultas analíticas (JOIN, GROUP BY/HAVING, subconsulta, CTE, window) | `sql/08_consultas.sql`, resumo em `docs/desempenho.md` §2 |
| 3.4 ≥ 10 mil reservas com generate_series/random() | `sql/07_carga.sql` (10.954 + 17 do seed) |
| 3.4 2 índices com EXPLAIN ANALYZE antes/depois | `sql/09_indices.sql`, `docs/desempenho.md`, `docs/evidencias/explain_*.txt` |
| 3.5 Duas sessões simultâneas | `docs/concorrencia.md`, `scripts/concorrencia.sh`, `docs/evidencias/concorrencia_saida.txt` |
| 3.5 Role `app_reservas` só com EXECUTE e SELECT em views | `sql/05_permissions.sql`; testado em `tests/testes_regras.sql` |
| 2. As 4 funcionalidades da aplicação | `app/main.py` |
| Banco populado com salas, alunos e recursos | `sql/06_seed.sql` |

## Estrutura

```
sql/       00 setup · 01 schema · 02 triggers · 03 functions · 04 views · 05 permissões · 06 seed · 07 carga · 08 consultas · 09 índices
app/       main.py (menu) · db.py (conexão como app_reservas)
tests/     testes_regras.sql (como app_reservas) · verifica_log.sql (auditoria)
docs/      modelagem · desempenho · concorrencia · CONTRATO (nomes e assinaturas) · evidencias/
```
