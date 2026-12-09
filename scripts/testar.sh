#!/usr/bin/env bash
# Recria o banco, roda os testes como app_reservas e confere a auditoria como postgres.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a

./scripts/reset_db.sh >/dev/null

echo "##### Testes (conectado como app_reservas) #####"
docker compose exec -T -e PGPASSWORD="$APP_SENHA" db \
  stdbuf -oL psql -h localhost -U app_reservas -d reservas 2>&1 < tests/testes_regras.sql  # stdbuf: erros e saída na ordem

echo
echo "##### Auditoria (conectado como postgres) #####"
docker compose exec -T db psql -U postgres -d reservas < tests/verifica_log.sql
