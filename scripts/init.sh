#!/bin/bash
set -e

# Script de inicialización para primer despliegue en VM nueva
# Uso: ./scripts/init.sh [ambiente]
# Ambientes: dev, test, main

AMBIENTE=${1:-dev}
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

is_supported_odoo_version() {
  [[ "$1" =~ ^(18\.0|19\.0)$ ]]
}

env_get() {
  local key=$1
  grep "^$key=" .env | tail -n 1 | cut -d'=' -f2-
}

env_set() {
  local key=$1
  local value=$2

  if grep -q "^$key=" .env; then
    sed -i "s|^$key=.*|$key=$value|" .env
  else
    printf '%s=%s\n' "$key" "$value" >> .env
  fi
}

prompt_env_value() {
  local key=$1
  local prompt=$2
  local default_value=$3
  local value

  read -p "$prompt [$default_value]: " value
  value=${value:-$default_value}
  env_set "$key" "$value"
}

echo "🚀 Inicializando Odoo Deployment Template para ambiente: $AMBIENTE"
echo "📍 Directorio del proyecto: $PROJECT_DIR"

# Validar ambiente
if [[ ! "$AMBIENTE" =~ ^(dev|test|main)$ ]]; then
  echo "❌ Error: Ambiente debe ser dev, test o main"
  echo "Uso: ./scripts/init.sh [dev|test|main]"
  exit 1
fi

# Verificar que estamos en el directorio correcto
if [ ! -f "$PROJECT_DIR/docker-compose.yml" ]; then
  echo "❌ Error: No se encontró docker-compose.yml en $PROJECT_DIR"
  echo "Este script debe ejecutarse desde el directorio raíz del proyecto"
  exit 1
fi

cd "$PROJECT_DIR"

# ============================================
# 1. Detectar sistema operativo
# ============================================
echo "🔍 Detectando sistema operativo..."

if [ -f /etc/os-release ]; then
  . /etc/os-release
  OS=$ID
  OS_VERSION=$VERSION_ID
else
  echo "❌ Error: No se pudo detectar el sistema operativo"
  exit 1
fi

echo "✅ Sistema detectado: $OS $OS_VERSION"

# ============================================
# 2. Verificar dependencias
# ============================================
echo "🔍 Verificando dependencias..."

# Verificar Docker
if ! command -v docker &> /dev/null; then
  echo "❌ Error: Docker no está instalado"
  echo "Por favor instala Docker: https://docs.docker.com/engine/install/"
  exit 1
else
  echo "✅ Docker instalado"
fi

# Verificar docker compose
if ! docker compose version &> /dev/null; then
  echo "❌ Error: docker compose no está instalado"
  echo "Por favor instala docker compose: https://docs.docker.com/compose/install/"
  exit 1
else
  echo "✅ docker compose instalado"
fi

# Verificar git
if ! command -v git &> /dev/null; then
  echo "❌ Error: git no está instalado"
  echo "Por favor instala git"
  exit 1
else
  echo "✅ git instalado"
fi

# Verificar curl
if ! command -v curl &> /dev/null; then
  echo "❌ Error: curl no está instalado"
  echo "Por favor instala curl"
  exit 1
else
  echo "✅ curl instalado"
fi

# Verificar openssl
if ! command -v openssl &> /dev/null; then
  echo "❌ Error: openssl no está instalado"
  echo "Por favor instala openssl"
  exit 1
else
  echo "✅ openssl instalado"
fi

echo "✅ Todas las dependencias verificadas correctamente"

# ============================================
# 3. Generar secrets
# ============================================
echo "🔐 Generando secrets..."

# Función para generar secret si es placeholder
generate_secret_if_placeholder() {
  local file=$1
  local secret_name=$2

  if [ ! -f "$file" ]; then
    openssl rand -base64 32 > "$file"
    echo "✅ Secret $secret_name generado"
  else
    local current_value=$(cat "$file")
    if [ "$current_value" = "CHANGE_ME_GENERATE_WITH_OPENSSL_RAND_BASE64_32" ] || [ -z "$current_value" ]; then
      openssl rand -base64 32 > "$file"
      echo "✅ Secret $secret_name sobrescrito (era placeholder)"
    else
      echo "⚠️  Secret $secret_name ya existe con valor real, omitiendo..."
    fi
  fi
}

generate_secret_if_placeholder "secret/odoo_pg_password.txt" "odoo_pg_password.txt"
generate_secret_if_placeholder "secret/postgresql_password.txt" "postgresql_password.txt"

# ============================================
# 4. Configurar archivo .env
# ============================================
echo "📝 Configurando archivo .env..."

# Crear .env si no existe
if [ ! -f "$PROJECT_DIR/.env" ]; then
  echo "📄 Creando archivo .env desde template..."
  # Crear .env básico con valores por defecto
  cat > "$PROJECT_DIR/.env" << EOF
# Ambiente: $AMBIENTE
# Cliente: (configurado dinámicamente)

COMPOSE_PROJECT_NAME=
ODOO_VERSION=19.0
ODOO_CONTAINER_NAME=
PG_CONTAINER_NAME=
WEBHOOK_CONTAINER_NAME=
CLIENTE=
AMBIENTE=$AMBIENTE

# ============================================
# CONFIGURACIÓN DE PUERTOS
# ============================================
# Puerto HTTP principal de Odoo (interfaz web)
ODOO_HTTP_PORT=8069
# Puerto XMLRPC (API)
ODOO_XMLRPC_PORT=8071
# Puerto Longpolling (para notificaciones en tiempo real)
ODOO_LONGP_PORT=8072
# Puerto PostgreSQL (solo si necesitas acceso externo a DB)
PG_PORT=5432
ODOO_TIME_ZONE=America/Mexico_City
ODOO_PG_HOST=postgresql-odoo-dev
ODOO_PG_PORT=5432
ODOO_PG_USER=odoo
ODOO_PG_PASSWORD=odoo
ODOO_PG_DBNAME=odoo
ODOO_PG_PASSWORD_FILE=/run/secrets/odoo_pg_password

# ============================================
# CONFIGURACIÓN DE POSTGRESQL
# ============================================
PG_VERSION=16
PG_USER=postgres
PG_DBNAME=postgres
PG_DATA_DIR=/var/lib/postgresql/data
PG_PASSWORD_FILE=/run/secrets/postgresql_password

# ============================================
# CONFIGURACIÓN DE REPOSITORIOS
# ============================================
# Repositorio raiz de addons del cliente (requerido).
# Puede contener modulos directos, carpetas con modulos y submodulos recursivos.
ADDONS_REPO=[cliente]/[addons]
ADDONS_BRANCH=19.0
# pinned: usa los commits de submodulos fijados por ADDONS_REPO.
# remote: trae la ultima revision de la rama remota configurada en cada submodulo.
# Usa remote si los webhooks tambien se configuran en los repos de submodulos.
SUBMODULE_UPDATE_MODE=remote

# Repositorio de enterprise (opcional, default a odoo/enterprise)
ENTERPRISE_REPO=https://github.com/odoo/enterprise.git
ENTERPRISE_BRANCH=19.0

# Rama que activa deploy via webhook. Si queda vacia, usa ADDONS_BRANCH.
WEBHOOK_DEPLOY_BRANCH=

# ============================================
# CONFIGURACIÓN DE GITHUB
# ============================================
# Personal Access Token para repositorio privado de addons y submodulos
GITHUB_PAT=CHANGE_ME
# Personal Access Token específico para Odoo Enterprise (requerido si usas enterprise)
GITHUB_ENTERPRISE_PAT=CHANGE_ME

# ============================================
# CONFIGURACIÓN DE WEBHOOK
# ============================================
WEBHOOK_PORT=3000
WEBHOOK_SECRET=

# ============================================
# CONFIGURACIÓN DE ACTUALIZACIÓN AUTOMÁTICA
# ============================================
# Auto-upgrade módulos al iniciar (true/false)
AUTO_UPGRADE=true
# changed: actualiza solo modulos detectados por cambios de git.
# all: ejecuta -u all.
# none: no ejecuta actualizacion aunque AUTO_UPGRADE sea true.
UPDATE_MODULES_MODE=all
# Opcional: fuerza una lista de modulos separada por coma. Ej: sale_custom,stock_custom
UPDATE_MODULES_LIST=

# ============================================
# COMANDOS ADICIONALES DE ODOO
# ============================================
# Opciones adicionales para el comando odoo
ODOO_CMD_OPTS=

# Preservar configuracion existente en servidores ya instalados.
# Si estan en true, redeploy.sh/entrypoint no regeneran estos archivos.
PRESERVE_ODOO_CONF=false
PRESERVE_SECRETS=false
EOF
fi

# Extraer cliente y ambiente del nombre del directorio
# Formato: odoo-[cliente]-[ambiente]
PROJECT_DIR_NAME=$(basename "$PROJECT_DIR")
CLIENTE=$(echo "$PROJECT_DIR_NAME" | cut -d'-' -f2)
AMBIENTE_DIR=$(echo "$PROJECT_DIR_NAME" | cut -d'-' -f3)

# Configurar nombres dinámicamente usando CLIENTE y AMBIENTE
sed -i "s/COMPOSE_PROJECT_NAME=.*/COMPOSE_PROJECT_NAME=odoo-$CLIENTE-$AMBIENTE_DIR/" "$PROJECT_DIR/.env"
sed -i "s/ODOO_CONTAINER_NAME=.*/ODOO_CONTAINER_NAME=odoo-$CLIENTE-$AMBIENTE_DIR/" "$PROJECT_DIR/.env"
sed -i "s/PG_CONTAINER_NAME=.*/PG_CONTAINER_NAME=postgresql-$CLIENTE-$AMBIENTE_DIR/" "$PROJECT_DIR/.env" || true
sed -i "s/WEBHOOK_CONTAINER_NAME=.*/WEBHOOK_CONTAINER_NAME=webhook-$CLIENTE-$AMBIENTE_DIR/" "$PROJECT_DIR/.env" || true

echo "✅ Archivo .env configurado"

# ============================================
# 4.1 Configurar version de Odoo y ramas
# ============================================
CURRENT_ODOO_VERSION=$(env_get ODOO_VERSION)
CURRENT_ODOO_VERSION=${CURRENT_ODOO_VERSION:-19.0}

while true; do
  read -p "Version de Odoo para este ambiente (18.0 o 19.0) [$CURRENT_ODOO_VERSION]: " ODOO_VERSION_INPUT
  ODOO_VERSION_INPUT=${ODOO_VERSION_INPUT:-$CURRENT_ODOO_VERSION}
  if is_supported_odoo_version "$ODOO_VERSION_INPUT"; then
    env_set "ODOO_VERSION" "$ODOO_VERSION_INPUT"
    break
  fi
  echo "Version no soportada. Usa 18.0 o 19.0."
done

DEFAULT_ADDONS_BRANCH=$(env_get ADDONS_BRANCH)
DEFAULT_ADDONS_BRANCH=${DEFAULT_ADDONS_BRANCH:-$ODOO_VERSION_INPUT}
DEFAULT_ENTERPRISE_BRANCH=$(env_get ENTERPRISE_BRANCH)
DEFAULT_ENTERPRISE_BRANCH=${DEFAULT_ENTERPRISE_BRANCH:-$ODOO_VERSION_INPUT}

prompt_env_value "ADDONS_BRANCH" "Rama del repo raiz de addons para ambiente $AMBIENTE" "$DEFAULT_ADDONS_BRANCH"
DEFAULT_SUBMODULE_UPDATE_MODE=$(env_get SUBMODULE_UPDATE_MODE)
DEFAULT_SUBMODULE_UPDATE_MODE=${DEFAULT_SUBMODULE_UPDATE_MODE:-remote}
prompt_env_value "SUBMODULE_UPDATE_MODE" "Modo de actualizacion de submodulos (pinned o remote)" "$DEFAULT_SUBMODULE_UPDATE_MODE"
DEFAULT_UPDATE_MODULES_MODE=$(env_get UPDATE_MODULES_MODE)
DEFAULT_UPDATE_MODULES_MODE=${DEFAULT_UPDATE_MODULES_MODE:-all}
prompt_env_value "UPDATE_MODULES_MODE" "Modo de actualizacion de modulos Odoo (changed, all o none)" "$DEFAULT_UPDATE_MODULES_MODE"
prompt_env_value "ENTERPRISE_BRANCH" "Rama de Odoo Enterprise" "$DEFAULT_ENTERPRISE_BRANCH"

CURRENT_ADDONS_BRANCH=$(env_get ADDONS_BRANCH)
DEFAULT_WEBHOOK_BRANCH=$(env_get WEBHOOK_DEPLOY_BRANCH)
DEFAULT_WEBHOOK_BRANCH=${DEFAULT_WEBHOOK_BRANCH:-$CURRENT_ADDONS_BRANCH}
prompt_env_value "WEBHOOK_DEPLOY_BRANCH" "Rama que debe activar el webhook de este ambiente" "$DEFAULT_WEBHOOK_BRANCH"

# ============================================
# 5. Dar permisos a scripts
# ============================================
echo "🔧 Configurando permisos de scripts..."

chmod +x scripts/deploy.sh 2>/dev/null || true
chmod +x scripts/first-deploy.sh 2>/dev/null || true
chmod +x scripts/redeploy.sh 2>/dev/null || true
chmod +x scripts/common-deploy.sh 2>/dev/null || true
chmod +x scripts/init.sh 2>/dev/null || true
chmod +x scripts/install-webhook.sh 2>/dev/null || true
chmod +x init-scripts/*.sh 2>/dev/null || true

echo "✅ Permisos configurados"

# ============================================
# 6. Verificar y solicitar configuración de repos
# ============================================
echo "🔍 Verificando configuración de repos..."

ADDONS_REPO=$(grep ADDONS_REPO .env | cut -d'=' -f2)
ENTERPRISE_REPO=$(grep ENTERPRISE_REPO .env | cut -d'=' -f2)

if [[ "$ADDONS_REPO" == *"["*"]"* ]] || [ -z "$ADDONS_REPO" ]; then
  echo "❌ ADDONS_REPO no está configurado o es un placeholder"
  while [ -z "$ADDONS_REPO_INPUT" ]; do
    read -p "📝 Ingresa la URL del repositorio de addons custom (HTTPS, requerido): " ADDONS_REPO_INPUT
    if [ -z "$ADDONS_REPO_INPUT" ]; then
      echo "⚠️  ADDONS_REPO es requerido. Por favor ingresa una URL válida."
    fi
  done
  sed -i "s|ADDONS_REPO=.*|ADDONS_REPO=$ADDONS_REPO_INPUT|" .env
  echo "✅ ADDONS_REPO actualizado"
fi

if [[ "$ENTERPRISE_REPO" == *"["*"]"* ]] || [ -z "$ENTERPRISE_REPO" ]; then
  echo "❌ ENTERPRISE_REPO no está configurado o es un placeholder"
  read -p "📝 Ingresa la URL del repositorio de enterprise (HTTPS, o presiona Enter para usar odoo/enterprise): " ENTERPRISE_REPO_INPUT
  if [ -n "$ENTERPRISE_REPO_INPUT" ]; then
    sed -i "s|ENTERPRISE_REPO=.*|ENTERPRISE_REPO=$ENTERPRISE_REPO_INPUT|" .env
    echo "✅ ENTERPRISE_REPO actualizado"
  else
    sed -i "s|ENTERPRISE_REPO=.*|ENTERPRISE_REPO=https://github.com/odoo/enterprise.git|" .env
    echo "✅ ENTERPRISE_REPO configurado a odoo/enterprise por defecto"
  fi
fi

# ============================================
# 7. Verificar y solicitar configuración de GitHub PAT
# ============================================
GITHUB_PAT=$(grep GITHUB_PAT .env | cut -d'=' -f2)

if [ -z "$GITHUB_PAT" ] || [[ "$GITHUB_PAT" == *"CHANGE_ME"* ]]; then
  echo "❌ GITHUB_PAT no está configurado o es un placeholder"
  echo "📝 Este token es necesario para clonar el repositorio privado de addons y sus submodulos"
  read -p "🔑 Ingresa tu Personal Access Token de GitHub: " GITHUB_PAT_INPUT
  if [ -n "$GITHUB_PAT_INPUT" ]; then
    sed -i "s|GITHUB_PAT=.*|GITHUB_PAT=$GITHUB_PAT_INPUT|" .env
    echo "✅ GITHUB_PAT actualizado"
  else
    echo "⚠️  GITHUB_PAT no fue proporcionado. Clonación de repos privados fallará."
  fi
fi

GITHUB_ENTERPRISE_PAT=$(grep GITHUB_ENTERPRISE_PAT .env | cut -d'=' -f2)
ENTERPRISE_REPO=$(grep ENTERPRISE_REPO .env | cut -d'=' -f2)

if [[ "$ENTERPRISE_REPO" == *"odoo/enterprise"* ]] && ([ -z "$GITHUB_ENTERPRISE_PAT" ] || [[ "$GITHUB_ENTERPRISE_PAT" == *"CHANGE_ME"* ]]); then
  echo "❌ GITHUB_ENTERPRISE_PAT no está configurado o es un placeholder"
  echo "📝 Este token es necesario para clonar el repositorio de Odoo Enterprise"
  echo "💡 Necesitas acceso al repositorio odoo/enterprise en GitHub"
  read -p "🔑 Ingresa tu Personal Access Token para Odoo Enterprise: " GITHUB_ENTERPRISE_PAT_INPUT
  if [ -n "$GITHUB_ENTERPRISE_PAT_INPUT" ]; then
    sed -i "s|GITHUB_ENTERPRISE_PAT=.*|GITHUB_ENTERPRISE_PAT=$GITHUB_ENTERPRISE_PAT_INPUT|" .env
    echo "✅ GITHUB_ENTERPRISE_PAT actualizado"
  else
    echo "⚠️  GITHUB_ENTERPRISE_PAT no fue proporcionado. Enterprise no será clonado."
  fi
fi

# ============================================
# 8. Verificar y solicitar configuración de WEBHOOK_SECRET
# ============================================
WEBHOOK_SECRET=$(grep WEBHOOK_SECRET .env | cut -d'=' -f2)

if [ -z "$WEBHOOK_SECRET" ] || [[ "$WEBHOOK_SECRET" == *"change-me"* ]]; then
  echo "❌ WEBHOOK_SECRET no está configurado o es un placeholder"
  echo "🔐 Generando WEBHOOK_SECRET automáticamente..."
  WEBHOOK_SECRET_GENERATED=$(openssl rand -base64 32)
  sed -i "s|WEBHOOK_SECRET=.*|WEBHOOK_SECRET=$WEBHOOK_SECRET_GENERATED|" .env
  echo "✅ WEBHOOK_SECRET generado y actualizado"
fi

# ============================================
# 9. Limpiar volúmenes existentes (primer despliegue)
# ============================================
echo "🧹 Limpiando volúmenes existentes para primer despliegue limpio..."
docker compose down -v 2>/dev/null || true
echo "✅ Volúmenes limpiados"

# ============================================
# 10. Instalar webhook server (opcional)
# ============================================
echo "🔧 ¿Deseas instalar el webhook server con pm2? (y/n)"
read -r response
if [[ "$response" =~ ^[Yy]$ ]]; then
  bash "$SCRIPT_DIR/install-webhook.sh" "$AMBIENTE"
fi

# ============================================
# 11. Ejecutar first-deploy.sh por primera vez
# ============================================
echo ""
echo "🚀 Ejecutando deploy.sh por primera vez para levantar todo..."
echo "Usando first-deploy.sh para el primer despliegue."
bash "$SCRIPT_DIR/first-deploy.sh" "$AMBIENTE"

# ============================================
# 12. Resumen y próximos pasos
# ============================================
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "✅ Inicialización completada exitosamente!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "📋 Resumen:"
echo "  - Ambiente: $AMBIENTE"
echo "  - Cliente: $CLIENTE"
echo "  - Directorio: $PROJECT_DIR"
echo "  - Nombre del proyecto: odoo-$CLIENTE-$AMBIENTE_DIR"
echo "  - Secrets generados"
echo "  - Archivo .env configurado"
echo ""
echo "📝 Próximos pasos:"
echo "  1. Revisa y edita .env con tus valores específicos"
echo "  2. Configura GITHUB_PAT con tu Personal Access Token"
echo "  3. Verifica las URLs de repositorios (ADDONS_REPO, ENTERPRISE_REPO)"
echo "  4. Los contenedores ya están levantados gracias a deploy.sh"
echo "  5. Configura el webhook en GitHub para CI/CD automático"
echo ""
echo "🌐 Una vez levantado, accede a: http://localhost:$(grep ODOO_HTTP_PORT .env | cut -d'=' -f2)"
echo ""
echo "💡 El nombre del directorio ($PROJECT_DIR) se usará como COMPOSE_PROJECT_NAME"
echo ""
