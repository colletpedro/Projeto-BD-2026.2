#!/usr/bin/env bash
# Recria o banco do zero e roda os scripts SQL na ordem.
# Uso: ./scripts/reset_db.sh            (estrutura + dados básicos)
#      ./scripts/reset_db.sh --carga    (também a carga de ~12 mil reservas)
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a

docker compose up -d --wait db >/dev/null

PSQL=(docker compose exec -T db psql -U postgres -v ON_ERROR_STOP=1 -q)

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS reservas WITH (FORCE);" -c "CREATE DATABASE reservas;"

ARQUIVOS=(00_setup 01_schema 02_triggers 03_functions 04_views 05_permissions 06_seed)
if [[ "${1:-}" == "--carga" ]]; then ARQUIVOS+=(07_carga); fi

for f in "${ARQUIVOS[@]}"; do
  echo ">> sql/$f.sql"
  "${PSQL[@]}" -d reservas -v app_senha="$APP_SENHA" -f "/sql/$f.sql"
done
echo "Banco pronto."
