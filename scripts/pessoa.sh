#!/usr/bin/env bash
# Demonstração de concorrência ao vivo, um terminal para cada pessoa.
# Uso: ./scripts/pessoa.sh A   (num terminal)   e depois   ./scripts/pessoa.sh B   (no outro)
# Conecta como app_reservas, lendo a senha do .env sem mostrá-la.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  A|a) arquivo=pessoa_a ;;
  B|b) arquivo=pessoa_b ;;
  *) echo "Uso: ./scripts/pessoa.sh A  ou  ./scripts/pessoa.sh B"; exit 1 ;;
esac
set -a; source .env; set +a
docker compose exec -e PGPASSWORD="$APP_SENHA" db \
  psql -h localhost -U app_reservas -d reservas -f "/sql/demo/$arquivo.sql"
