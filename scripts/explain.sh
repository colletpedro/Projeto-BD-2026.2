#!/usr/bin/env bash
# Compara EXPLAIN (ANALYZE, BUFFERS) sem e com os índices de sql/09_indices.sql.
# Saídas: docs/evidencias/explain_antes.txt e explain_depois.txt. Deixa os índices criados
# (para voltar ao estado "sem índices": ./scripts/reset_db.sh --carga).
set -euo pipefail
cd "$(dirname "$0")/.."

psql_pg() { docker compose exec -T db psql -U postgres -d reservas -q "$@"; }

# Consultas-alvo: a da agenda (app, opção 1) e a contagem do limite de 3 (trigger).
consultas() {
  cat <<'SQL'
SET search_path = reservas;
\pset pager off
SELECT id AS sala FROM sala WHERE codigo = 'S101' \gset
SELECT current_date - 40 AS dia \gset
\echo '=== Q1: agenda da sala S101 em um dia ==='
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM v_agenda_dia WHERE sala_id = :sala AND dia = :'dia' ORDER BY inicio;
\echo '=== Q2: reservas ativas futuras do usuário 5 (contagem do trigger) ==='
EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM reserva
 WHERE usuario_id = 5 AND status = 'ATIVA' AND lower(periodo) > now();
SQL
}

mkdir -p docs/evidencias
# Estado limpo: remove os índices (se existirem) e atualiza as estatísticas.
psql_pg -c "DROP INDEX IF EXISTS reservas.idx_reserva_sala_dia, reservas.idx_reserva_usuario_futuras; ANALYZE reservas.reserva;"

# A primeira execução só aquece o cache; a segunda é a que fica registrada.
consultas | psql_pg >/dev/null
consultas | psql_pg > docs/evidencias/explain_antes.txt

psql_pg < sql/09_indices.sql
consultas | psql_pg >/dev/null
consultas | psql_pg > docs/evidencias/explain_depois.txt

grep -E '===|Scan|Execution Time' docs/evidencias/explain_antes.txt  | sed 's/^/ANTES  /'
grep -E '===|Scan|Execution Time' docs/evidencias/explain_depois.txt | sed 's/^/DEPOIS /'
