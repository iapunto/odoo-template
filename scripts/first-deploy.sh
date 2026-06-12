#!/bin/bash
set -e

# Primer despliegue: prepara archivos, permite limpiar volumenes desde init.sh
# y levanta PostgreSQL + Odoo.
# Uso: ./scripts/first-deploy.sh <ambiente>

AMBIENTE=${1:-dev}
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

cd "$PROJECT_DIR"
source "$SCRIPT_DIR/common-deploy.sh"

echo "Iniciando primer despliegue"
validate_environment "$AMBIENTE"
ensure_env_file "$AMBIENTE"
prepare_deploy_files

echo "Levantando PostgreSQL y Odoo..."
docker compose up -d --build

echo ""
echo "Primer despliegue completado"
echo "Ver estado: docker compose ps"
echo "Ver logs Odoo: docker compose logs -f odoo"
