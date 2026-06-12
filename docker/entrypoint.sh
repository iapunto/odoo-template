#!/bin/bash
set -e

echo "🚀 Iniciando entrypoint de Odoo..."

# =========================
# VARIABLES
# =========================

: ${ADDONS_PATH:=/mnt/extra-addons/custom}
: ${ENTERPRISE_PATH:=/mnt/extra-addons/enterprise}
: ${SUBMODULE_UPDATE_MODE:=pinned}
: ${UPDATE_MODULES_MODE:=changed}
: ${AUTO_UPGRADE:=false}
: ${PRESERVE_ODOO_CONF:=false}
: ${CHANGED_FILES_FILE:=/tmp/odoo_changed_files.txt}

if [ "$SUBMODULE_UPDATE_MODE" != "pinned" ] && [ "$SUBMODULE_UPDATE_MODE" != "remote" ]; then
  echo "SUBMODULE_UPDATE_MODE debe ser 'pinned' o 'remote'. Valor actual: $SUBMODULE_UPDATE_MODE"
  exit 1
fi

if [ "$UPDATE_MODULES_MODE" != "changed" ] && [ "$UPDATE_MODULES_MODE" != "all" ] && [ "$UPDATE_MODULES_MODE" != "none" ]; then
  echo "UPDATE_MODULES_MODE debe ser 'changed', 'all' o 'none'. Valor actual: $UPDATE_MODULES_MODE"
  exit 1
fi

: > "$CHANGED_FILES_FILE"

# Configurar Git para usar PAT si está disponible
if [ -n "$GITHUB_PAT" ]; then
  echo "🔑 Configurando autenticación con GitHub PAT..."
  git config --global credential.helper store
  echo "https://oauth2:${GITHUB_PAT}@github.com" > ~/.git-credentials
  git config --global url."https://oauth2:${GITHUB_PAT}@github.com/".insteadOf https://github.com/
  # Configurar reemplazo automático de SSH a HTTPS para submodules
  git config --global url."https://oauth2:${GITHUB_PAT}@github.com/".insteadOf git@github.com:
fi

# Configurar PAT específico para Enterprise si está disponible
if [ -n "$GITHUB_ENTERPRISE_PAT" ]; then
  echo "🔑 Configurando autenticación con GitHub Enterprise PAT..."
  # Se usará específicamente en la función de clonación de enterprise
fi

# =========================
# FUNCIONES
# =========================

clone_or_update_repo() {
  local repo_url=$1
  local branch=$2
  local target_dir=$3
  local name=$4
  local before_sha=""
  local after_sha=""

  if [ -z "$repo_url" ]; then
    echo "⚠️  $name no definido, saltando..."
    return
  fi

  # Ignorar repos con placeholders
  if [[ "$repo_url" == *"["* ]]; then
    echo "⚠️  $name contiene placeholders ([cliente], [addons], etc.), saltando..."
    return
  fi

  # Convertir URL SSH a HTTPS para usar GITHUB_PAT
  if [[ "$repo_url" == git@github.com:* ]]; then
    repo_url=$(echo "$repo_url" | sed 's|git@github.com:|https://github.com/|')
    echo "🔄 Convertida URL SSH a HTTPS para $name"
  fi

  # Para Odoo Enterprise, usar PAT específico y construir URL con autenticación
  if [[ "$name" == *"enterprise"* ]] && [ -n "$GITHUB_ENTERPRISE_PAT" ]; then
    # Extraer el repo de la URL (quitar https://github.com/)
    local repo_path=$(echo "$repo_url" | sed 's|https://github.com/||')
    # Construir URL con autenticación
    repo_url="https://oauth2:${GITHUB_ENTERPRISE_PAT}@github.com/${repo_path}"
    echo "🔑 Usando PAT específico para Enterprise"
  fi

  if [ ! -d "$target_dir/.git" ]; then
    echo "📦 Clonando $name..."
    # Si el directorio existe pero no es un repo git, eliminar contenido
    if [ -d "$target_dir" ]; then
      rm -rf "$target_dir"/*
      rm -rf "$target_dir"/.[!.]* 2>/dev/null || true
    fi
    mkdir -p "$target_dir"
    # Agregar timeout de 10 minutos para evitar bloqueos indefinidos
    timeout 600 git clone --depth 1 -b "$branch" "$repo_url" "$target_dir" || {
      echo "❌ Error: Timeout o fallo al clonar $name"
      exit 1
    }
    # Inicializar y actualizar submodules si existen
    cd "$target_dir"
    if [ -f .gitmodules ]; then
      echo "📦 Detectados submodules, inicializando..."
      git submodule sync --recursive
      if [ "$SUBMODULE_UPDATE_MODE" = "remote" ]; then
        git submodule update --init --recursive --remote
      else
        git submodule update --init --recursive
      fi
    fi
  else
    echo "🔄 Actualizando $name..."
    cd "$target_dir"
    before_sha=$(git rev-parse HEAD)
    git fetch origin "$branch"
    git reset --hard "origin/$branch"
    after_sha=$(git rev-parse HEAD)
    if [ "$before_sha" != "$after_sha" ]; then
      git diff --name-only "$before_sha" "$after_sha" | while IFS= read -r changed_path; do
        [ -n "$changed_path" ] && printf '%s/%s\n' "$target_dir" "$changed_path" >> "$CHANGED_FILES_FILE"
      done
    fi
    # Actualizar submodules si existen
    if [ -f .gitmodules ]; then
      echo "📦 Actualizando submodules..."
      git submodule sync --recursive
      if [ "$SUBMODULE_UPDATE_MODE" = "remote" ]; then
        git submodule update --init --recursive --remote
      else
        git submodule update --init --recursive
      fi
    fi
  fi
}

wait_for_db() {
  echo "⏳ Esperando a PostgreSQL..."
  until pg_isready -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER"; do
    sleep 2
  done
  echo "✅ PostgreSQL disponible"
}

discover_addons_path() {
  local roots=("$ADDONS_PATH" "$ENTERPRISE_PATH")
  local discovered=""
  local root manifest module_dir addons_dir

  for root in "${roots[@]}"; do
    [ -d "$root" ] || continue

    while IFS= read -r manifest; do
      module_dir=$(dirname "$manifest")
      addons_dir=$(dirname "$module_dir")

      case ",$discovered," in
        *",$addons_dir,"*) ;;
        *)
          if [ -z "$discovered" ]; then
            discovered="$addons_dir"
          else
            discovered="$discovered,$addons_dir"
          fi
          ;;
      esac
    done < <(find "$root" -name "__manifest__.py" -type f | sort)
  done

  if [ -z "$discovered" ]; then
    discovered="$ADDONS_PATH,$ENTERPRISE_PATH"
  fi

  echo "$discovered"
}

module_name_from_manifest() {
  basename "$(dirname "$1")"
}

modules_under_path() {
  local path=$1
  local search_path=$path
  local current

  [ -e "$search_path" ] || return
  [ -d "$search_path" ] || search_path=$(dirname "$search_path")

  current="$search_path"
  while [ "$current" != "/" ] && [ -n "$current" ]; do
    if [ -f "$current/__manifest__.py" ]; then
      basename "$current"
      return
    fi
    current=$(dirname "$current")
  done

  find "$search_path" -name "__manifest__.py" -type f 2>/dev/null | while IFS= read -r manifest; do
    module_name_from_manifest "$manifest"
  done
}

changed_modules() {
  local modules_file="/tmp/odoo_changed_modules.txt"
  : > "$modules_file"

  if [ -n "$UPDATE_MODULES_LIST" ]; then
    echo "$UPDATE_MODULES_LIST"
    return
  fi

  if [ "$UPDATE_MODULES_MODE" = "all" ]; then
    echo "all"
    return
  fi

  if [ "$UPDATE_MODULES_MODE" = "none" ] || [ ! -s "$CHANGED_FILES_FILE" ]; then
    return
  fi

  while IFS= read -r changed_path; do
    modules_under_path "$changed_path" >> "$modules_file"
  done < "$CHANGED_FILES_FILE"

  sort -u "$modules_file" | paste -sd, -
}

write_odoo_conf() {
  local addons_path
  addons_path=$(discover_addons_path)

  echo "Generando addons_path detectado automaticamente..."
  echo "addons_path=$addons_path"

  cat > /etc/odoo/odoo.conf << EOF
[options]
http_port = ${ODOO_HTTP_PORT:-8069}
addons_path = $addons_path
data_dir = /var/lib/odoo
log_level = info
logfile = /var/log/odoo/odoo.log
EOF
}

# =========================
# CLONAR REPOS
# =========================

clone_or_update_repo "$ADDONS_REPO" "$ADDONS_BRANCH" "$ADDONS_PATH" "addons custom"
clone_or_update_repo "$ENTERPRISE_REPO" "$ENTERPRISE_BRANCH" "$ENTERPRISE_PATH" "enterprise"

if [ "$PRESERVE_ODOO_CONF" = "true" ] && [ -f /etc/odoo/odoo.conf ]; then
  echo "PRESERVE_ODOO_CONF=true; conservando /etc/odoo/odoo.conf existente."
else
  write_odoo_conf
fi

# =========================
# INSTALAR DEPENDENCIAS PYTHON DE MÓDULOS
# =========================

install_module_requirements() {
  local search_paths=("$ADDONS_PATH" "$ENTERPRISE_PATH")
  local req_files_found=0

  for search_root in "${search_paths[@]}"; do
    [ -d "$search_root" ] || continue

    while IFS= read -r req_file; do
      echo "📦 Instalando dependencias desde: $req_file"
      pip3 install --no-cache-dir --break-system-packages -r "$req_file" || {
        echo "⚠️  Error instalando dependencias de $req_file (continuando...)"
      }
      req_files_found=$((req_files_found + 1))
    done < <(find "$search_root" -name "requirements.txt" -type f 2>/dev/null)
  done

  if [ "$req_files_found" -eq 0 ]; then
    echo "No se encontraron requirements.txt en módulos"
  else
    echo "✅ $req_files_found archivo(s) requirements.txt procesados"
  fi
}

install_module_requirements

# =========================
# ESPERAR DB
# =========================

wait_for_db

# Leer password del archivo secret si existe
if [ -f "$DB_PASSWORD_FILE" ]; then
  DB_PASSWORD=$(cat "$DB_PASSWORD_FILE")
fi

# Debug: mostrar variables de entorno
echo "🔍 Debug: DB_NAME=$DB_NAME"
echo "🔍 Debug: DB_HOST=$DB_HOST"
echo "🔍 Debug: DB_PORT=$DB_PORT"
echo "🔍 Debug: DB_USER=$DB_USER"
echo "🔍 Debug: DB_PASSWORD_FILE=$DB_PASSWORD_FILE"

# =========================
# CONFIGURACIÓN ODOO
# =========================

ODOO_ARGS="--db_host=$DB_HOST \
--db_port=$DB_PORT \
--db_user=$DB_USER \
--db_password=$DB_PASSWORD \
-d $DB_NAME \
-c /etc/odoo/odoo.conf \
$ODOO_CMD_OPTS"

if [ "$1" = "odoo" ] && [ "$#" -gt 1 ]; then
  echo "Ejecutando comando Odoo recibido con argumentos extra: ${*:2}"
  exec odoo $ODOO_ARGS "${@:2}"
fi

# =========================
# MIGRACIONES (OPCIONAL)
# =========================

SHOULD_UPGRADE="$AUTO_UPGRADE"
if [ "$UPDATE_MODULES_MODE" = "all" ] || [ -n "$UPDATE_MODULES_LIST" ]; then
  SHOULD_UPGRADE="true"
fi

if [ "$SHOULD_UPGRADE" = "true" ]; then
  echo "🔄 Ejecutando actualización de módulos..."
  MODULES_TO_UPDATE=$(changed_modules)

  if [ -z "$MODULES_TO_UPDATE" ] && [ -s "$CHANGED_FILES_FILE" ]; then
    echo "No fue posible mapear cambios a modulos concretos; actualizando todos."
    MODULES_TO_UPDATE="all"
  fi

  if [ -n "$MODULES_TO_UPDATE" ]; then
    echo "Actualizando modulos: $MODULES_TO_UPDATE"
    odoo $ODOO_ARGS -u "$MODULES_TO_UPDATE" --stop-after-init
  else
    echo "AUTO_UPGRADE activo, pero no hay modulos cambiados para actualizar."
  fi
else
  echo "Actualizacion de modulos desactivada. AUTO_UPGRADE=$AUTO_UPGRADE UPDATE_MODULES_MODE=$UPDATE_MODULES_MODE"
fi

# =========================
# INICIAR ODOO
# =========================

echo "🚀 Iniciando servidor Odoo..."
echo "🔍 Debug: Comando Odoo = odoo --db_host=$DB_HOST --db_port=$DB_PORT --db_user=$DB_USER --db_password=*** -d $DB_NAME -c /etc/odoo/odoo.conf $ODOO_CMD_OPTS"
exec odoo $ODOO_ARGS
