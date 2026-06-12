#!/bin/bash

validate_environment() {
  local environment=$1

  if [[ ! "$environment" =~ ^(dev|test|main)$ ]]; then
    echo "Error: Ambiente debe ser dev, test o main"
    exit 1
  fi
}

ensure_env_file() {
  local environment=$1

  if [ ! -f ".env" ]; then
    echo "Error: No existe el archivo .env"
    echo "Ejecuta primero: ./scripts/init.sh $environment"
    exit 1
  fi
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

env_get() {
  local key=$1
  grep "^$key=" .env | tail -n 1 | cut -d'=' -f2-
}

configure_dynamic_environment() {
  local project_dir cliente ambiente_dir

  project_dir=$(basename "$(pwd)")
  cliente=$(echo "$project_dir" | cut -d'-' -f2)
  ambiente_dir=$(echo "$project_dir" | cut -d'-' -f3)

  echo "Directorio del proyecto: $project_dir"
  echo "Cliente: $cliente"
  echo "Ambiente: $ambiente_dir"

  env_set "COMPOSE_PROJECT_NAME" "odoo-$cliente-$ambiente_dir"
  env_set "ODOO_CONTAINER_NAME" "odoo-$cliente-$ambiente_dir"
  env_set "PG_CONTAINER_NAME" "postgresql-$cliente-$ambiente_dir"
  env_set "WEBHOOK_CONTAINER_NAME" "webhook-$cliente-$ambiente_dir"
  env_set "ODOO_PG_HOST" "postgresql-$cliente-$ambiente_dir"
  env_set "ODOO_PG_PASSWORD_FILE" "/run/secrets/odoo_pg_password"
  env_set "PG_PASSWORD_FILE" "/run/secrets/postgresql_password"
}

create_project_dirs() {
  mkdir -p addons enterprise conf log odoo-data pg-data secret init-scripts
}

write_base_odoo_conf() {
  local odoo_http_port
  odoo_http_port=$(grep "^ODOO_HTTP_PORT=" .env | tail -n 1 | cut -d'=' -f2-)
  odoo_http_port=${odoo_http_port:-8069}

  cat > conf/odoo.conf << EOF
[options]
http_port = $odoo_http_port
addons_path = /mnt/extra-addons/custom,/mnt/extra-addons/enterprise
data_dir = /var/lib/odoo
log_level = info
logfile = /var/log/odoo/odoo.log
EOF
}

generate_secret_if_placeholder() {
  local file=$1
  local secret_name=$2

  if [ ! -f "$file" ]; then
    openssl rand -base64 32 > "$file"
    echo "Secret $secret_name generado"
  else
    local current_value
    current_value=$(cat "$file")
    if [ "$current_value" = "CHANGE_ME_GENERATE_WITH_OPENSSL_RAND_BASE64_32" ] || [ -z "$current_value" ]; then
      openssl rand -base64 32 > "$file"
      echo "Secret $secret_name sobrescrito"
    else
      echo "Secret $secret_name ya existe, manteniendo valor actual"
    fi
  fi
}

prepare_deploy_files() {
  local preserve_odoo_conf preserve_secrets

  echo "Configurando entorno..."
  configure_dynamic_environment

  echo "Creando directorios..."
  create_project_dirs

  preserve_odoo_conf=$(env_get "PRESERVE_ODOO_CONF")
  if [ "$preserve_odoo_conf" = "true" ] && [ -f "conf/odoo.conf" ]; then
    echo "PRESERVE_ODOO_CONF=true; conservando conf/odoo.conf existente"
  else
    echo "Generando odoo.conf base..."
    write_base_odoo_conf
  fi

  preserve_secrets=$(env_get "PRESERVE_SECRETS")
  if [ "$preserve_secrets" = "true" ]; then
    echo "PRESERVE_SECRETS=true; conservando secrets existentes"
  else
    echo "Verificando secrets..."
    generate_secret_if_placeholder "secret/odoo_pg_password.txt" "odoo_pg_password.txt"
    generate_secret_if_placeholder "secret/postgresql_password.txt" "postgresql_password.txt"
  fi
}
