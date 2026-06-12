#!/bin/bash
set -e

# Script para instalar webhook server con pm2
# Uso: ./scripts/install-webhook.sh [ambiente]
# Ambientes: dev, test, main

AMBIENTE=${1:-dev}
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$PROJECT_DIR/.env"

echo "Instalando webhook server con pm2 para ambiente: $AMBIENTE"

if [[ ! "$AMBIENTE" =~ ^(dev|test|main)$ ]]; then
  echo "Error: Ambiente debe ser dev, test o main"
  echo "Uso: ./scripts/install-webhook.sh [dev|test|main]"
  exit 1
fi

if [ ! -f "$ENV_FILE" ]; then
  echo "Error: No existe el archivo $ENV_FILE"
  exit 1
fi

env_get() {
  local key=$1
  grep "^$key=" "$ENV_FILE" | tail -n 1 | cut -d'=' -f2-
}

env_set() {
  local key=$1
  local value=$2

  if grep -q "^$key=" "$ENV_FILE"; then
    sed -i "s|^$key=.*|$key=$value|" "$ENV_FILE"
  else
    printf '%s=%s\n' "$key" "$value" >> "$ENV_FILE"
  fi
}

if ! command -v pm2 &> /dev/null; then
  echo "Instalando pm2..."
  npm install -g pm2
fi

export WEBHOOK_PORT=$(env_get WEBHOOK_PORT)
export WEBHOOK_SECRET=$(env_get WEBHOOK_SECRET)
export WEBHOOK_DEPLOY_BRANCH=$(env_get WEBHOOK_DEPLOY_BRANCH)
export ADDONS_BRANCH=$(env_get ADDONS_BRANCH)
export AMBIENTE=$(env_get AMBIENTE)
export WEBHOOK_PROJECT_DIR="$PROJECT_DIR"
export WEBHOOK_DEPLOY_SCRIPT="./scripts/redeploy.sh"

if [ -z "$WEBHOOK_PORT" ]; then
  echo "Error: WEBHOOK_PORT no esta configurado en $ENV_FILE"
  exit 1
fi

if [ -z "$WEBHOOK_SECRET" ] || [[ "$WEBHOOK_SECRET" == *"change-me"* ]]; then
  echo "WEBHOOK_SECRET no esta configurado; generando secreto dinamico..."
  WEBHOOK_SECRET=$(openssl rand -base64 32)
  env_set "WEBHOOK_SECRET" "$WEBHOOK_SECRET"
  echo "WEBHOOK_SECRET generado y actualizado en $ENV_FILE"
fi

echo "Instalando dependencias del webhook server..."
cd "$PROJECT_DIR/webhook-server"
npm install

echo "Deteniendo proceso existente (si existe)..."
pm2 delete "odoo-webhook-$AMBIENTE" 2>/dev/null || true

echo "Iniciando webhook server con pm2..."
WEBHOOK_DEPLOY_BRANCH_EFFECTIVE="${WEBHOOK_DEPLOY_BRANCH:-$ADDONS_BRANCH}"
env \
  WEBHOOK_PORT="$WEBHOOK_PORT" \
  WEBHOOK_SECRET="$WEBHOOK_SECRET" \
  WEBHOOK_DEPLOY_BRANCH="$WEBHOOK_DEPLOY_BRANCH_EFFECTIVE" \
  WEBHOOK_DEPLOY_SCRIPT="$WEBHOOK_DEPLOY_SCRIPT" \
  WEBHOOK_PROJECT_DIR="$WEBHOOK_PROJECT_DIR" \
  AMBIENTE="$AMBIENTE" \
  pm2 start server.js \
  --name "odoo-webhook-$AMBIENTE" \
  --log-date-format "YYYY-MM-DD HH:mm:ss Z"

pm2 save
pm2 startup | tail -n 1

echo ""
echo "Webhook server instalado y corriendo con pm2"
echo ""
echo "Informacion:"
echo "  - Nombre del proceso: odoo-webhook-$AMBIENTE"
echo "  - Puerto: $WEBHOOK_PORT"
echo "  - Rama deploy: $WEBHOOK_DEPLOY_BRANCH_EFFECTIVE"
echo "  - Endpoint: http://localhost:$WEBHOOK_PORT/webhook"
echo "  - Health check: http://localhost:$WEBHOOK_PORT/health"
echo ""
echo "Comandos utiles:"
echo "  - Ver estado: pm2 status"
echo "  - Ver logs: pm2 logs odoo-webhook-$AMBIENTE"
echo "  - Reiniciar: pm2 restart odoo-webhook-$AMBIENTE"
echo "  - Detener: pm2 stop odoo-webhook-$AMBIENTE"
