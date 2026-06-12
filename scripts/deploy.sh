#!/bin/bash
set -e

# Wrapper compatible.
# - Si PostgreSQL esta corriendo, ejecuta redeploy.
# - Si PostgreSQL no esta corriendo, ejecuta primer deploy.
# Uso: ./scripts/deploy.sh <ambiente>

AMBIENTE=${1:-dev}
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

cd "$PROJECT_DIR"

if docker compose ps --services --status running | grep -qx "postgresql"; then
  exec "$SCRIPT_DIR/redeploy.sh" "$AMBIENTE"
fi

exec "$SCRIPT_DIR/first-deploy.sh" "$AMBIENTE"
