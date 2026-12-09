#!/usr/bin/env bash
# Demonstração de segurança: primeiro como a aplicação (app_reservas), depois como administrador.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a
echo "===== Conectado como a APLICAÇÃO (app_reservas) ====="
docker compose exec -T -e PGPASSWORD="$APP_SENHA" db \
  psql -h localhost -U app_reservas -d reservas -f /sql/demo/seguranca_app.sql 2>&1
echo
echo "===== Conectado como ADMINISTRADOR (postgres) ====="
docker compose exec -T db psql -U postgres -d reservas -f /sql/demo/seguranca_admin.sql
