#!/bin/bash
set -e

# Redeploy para webhooks: no baja PostgreSQL ni elimina redes/volumenes.
# Recrea solo Odoo para que el entrypoint actualice repos, submodulos y modulos.
# Uso: ./scripts/redeploy.sh <ambiente>

AMBIENTE=${1:-dev}
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

cd "$PROJECT_DIR"
source "$SCRIPT_DIR/common-deploy.sh"

echo "Iniciando redeploy"
validate_environment "$AMBIENTE"
ensure_env_file "$AMBIENTE"
prepare_deploy_files

if ! docker compose ps --services --status running | grep -qx "postgresql"; then
  echo "Error: PostgreSQL no esta corriendo. Usa ./scripts/first-deploy.sh $AMBIENTE"
  exit 1
fi

echo "Recreando solo Odoo..."
docker compose build odoo
docker compose up -d --no-deps --force-recreate odoo

echo ""
echo "Redeploy completado"
echo "Ver logs Odoo: docker compose logs -f odoo"
