#!/usr/bin/env bash
# =============================================================================
# Bootstrap INTERACTIVO para desplegar odoo-template (iapunto) en Ubuntu Server 24
# Pregunta todo en el momento de correrlo. NO ejecutar como root (usa sudo).
#
#   chmod +x bootstrap-odoo.sh && ./bootstrap-odoo.sh
# =============================================================================
set -euo pipefail

c_info(){ printf "\n\033[1;34m==> %s\033[0m\n" "$1"; }
c_ok(){ printf "\033[1;32m✔ %s\033[0m\n" "$1"; }
c_warn(){ printf "\033[1;33m! %s\033[0m\n" "$1"; }

ask(){ # ask VAR "Pregunta" "default"
  local __var=$1 __prompt=$2 __def=${3:-} __ans
  if [ -n "$__def" ]; then read -rp "$__prompt [$__def]: " __ans; else read -rp "$__prompt: " __ans; fi
  __ans=${__ans:-$__def}
  printf -v "$__var" '%s' "$__ans"
}

ask_choice(){ # ask_choice VAR "Pregunta" "opt1 opt2 ..." default
  local __var=$1 __prompt=$2 __opts=$3 __def=$4 __ans
  while true; do
    read -rp "$__prompt ($__opts) [$__def]: " __ans
    __ans=${__ans:-$__def}
    for o in $__opts; do [ "$__ans" = "$o" ] && { printf -v "$__var" '%s' "$__ans"; return 0; }; done
    c_warn "Valor invalido. Opciones: $__opts"
  done
}

confirm(){ local __a; read -rp "$1 [s/N]: " __a; [[ "$__a" =~ ^[sSyY]$ ]]; }

ask_secret(){ # ask_secret VAR "Pregunta" (input oculto; vuelve a pedir si queda vacio)
  local __var=$1 __prompt=$2 __ans
  while true; do
    read -rsp "$__prompt: " __ans; echo
    [ -n "$__ans" ] && { printf -v "$__var" '%s' "$__ans"; return 0; }
    c_warn "No puede quedar vacio."
  done
}

# -----------------------------------------------------------------------------
# 1) Dependencias del servidor
# -----------------------------------------------------------------------------
if confirm "¿Instalar/verificar dependencias del servidor (Docker, Node, etc.)?"; then
  c_info "Instalando utilidades base"
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl gnupg git openssl nano

  if ! command -v docker >/dev/null 2>&1; then
    c_info "Instalando Docker Engine + plugin compose"
    sudo install -m 0755 -d /etc/apt/keyrings
    [ -f /etc/apt/keyrings/docker.asc ] || { sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc; sudo chmod a+r /etc/apt/keyrings/docker.asc; }
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
    sudo apt-get update
    sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    sudo systemctl enable --now docker
    sudo usermod -aG docker "$USER"
    c_warn "Tu usuario fue agregado al grupo docker. Si 'docker' pide sudo, ejecuta: newgrp docker (o reloguea)."
  else
    c_ok "Docker ya instalado"
  fi

  if ! command -v node >/dev/null 2>&1; then
    c_info "Instalando Node.js 20 LTS + pm2"
    curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash -
    sudo apt-get install -y nodejs
    sudo npm install -g pm2
  else
    c_ok "Node.js ya instalado"
    command -v pm2 >/dev/null 2>&1 || sudo npm install -g pm2
  fi
fi

# -----------------------------------------------------------------------------
# 2) Datos del proyecto
# -----------------------------------------------------------------------------
c_info "Configuracion del proyecto"
ask        CLIENTE   "Nombre del cliente"            "iapunto"
ask_choice AMBIENTE  "Ambiente"                       "dev test main" "dev"
ask_choice ODOO_VER  "Version de Odoo"                "18.0 19.0"     "19.0"
ask_choice CLONE     "Metodo de clonado"              "https ssh"     "https"

PROJECT_DIR="odoo-${CLIENTE}-${AMBIENTE}"
if [ "$CLONE" = "ssh" ]; then
  REPO_URL="git@github-iapunto:iapunto/odoo-template.git"
  c_warn "Asegurate de tener tu llave SSH y ~/.ssh/config con el host 'github-iapunto' en este servidor."
else
  REPO_URL="https://github.com/iapunto/odoo-template.git"
fi

# Puerto por defecto segun ambiente
case "$AMBIENTE" in test) DEF_PORT=8070;; *) DEF_PORT=8069;; esac

# -----------------------------------------------------------------------------
# 3) Clonar
# -----------------------------------------------------------------------------
if [ -d "$PROJECT_DIR" ]; then
  c_warn "El directorio $PROJECT_DIR ya existe; se reutiliza."
else
  c_info "Clonando $REPO_URL en $PROJECT_DIR"
  git clone "$REPO_URL" "$PROJECT_DIR"
fi
cd "$PROJECT_DIR"

# Asegurar permisos de ejecucion en los scripts del repo
chmod +x scripts/*.sh 2>/dev/null || true

# -----------------------------------------------------------------------------
# 4) Datos sensibles / repos de addons
# -----------------------------------------------------------------------------
c_info "Configuracion de addons y credenciales"
c_warn "Los repos de addons y enterprise son privados: se requieren PATs para clonarlos."
# PAT para repo de addons custom + sus submodulos (entrypoint usa GITHUB_PAT)
ask_secret GITHUB_PAT "GitHub PAT para addons/submodulos (read a repos privados)"
ask ADDONS_REPO "URL del repo de addons del cliente" ""
ask ADDONS_BRANCH "Rama de addons para $AMBIENTE"     "${ODOO_VER}-${AMBIENTE}"

# Odoo Enterprise (privado): PAT especifico (entrypoint usa GITHUB_ENTERPRISE_PAT)
if confirm "¿Usaras Odoo Enterprise (repo privado)?"; then
  ask_secret GITHUB_ENTERPRISE_PAT "GitHub PAT para Odoo Enterprise"
  ask ENTERPRISE_REPO "URL del repo de Enterprise" "https://github.com/odoo/enterprise.git"
else
  GITHUB_ENTERPRISE_PAT=""
  ENTERPRISE_REPO="https://github.com/odoo/enterprise.git"
fi

ask ODOO_PORT   "Puerto HTTP de Odoo"                 "$DEF_PORT"

# -----------------------------------------------------------------------------
# 5) Generar .env
# -----------------------------------------------------------------------------
c_info "Generando .env"
cp .env.example .env
set_env(){ local k=$1 v=$2; if grep -q "^$k=" .env; then sed -i "s|^$k=.*|$k=$v|" .env; else printf '%s=%s\n' "$k" "$v" >> .env; fi; }
set_env COMPOSE_PROJECT_NAME "odoo-${CLIENTE}-${AMBIENTE}"
set_env CLIENTE              "$CLIENTE"
set_env AMBIENTE             "$AMBIENTE"
set_env ODOO_VERSION         "$ODOO_VER"
set_env ENTERPRISE_BRANCH    "$ODOO_VER"
set_env ODOO_HTTP_PORT       "$ODOO_PORT"
set_env ADDONS_BRANCH        "$ADDONS_BRANCH"
set_env ENTERPRISE_REPO     "$ENTERPRISE_REPO"
[ -n "$GITHUB_PAT" ]            && set_env GITHUB_PAT            "$GITHUB_PAT"
[ -n "$GITHUB_ENTERPRISE_PAT" ] && set_env GITHUB_ENTERPRISE_PAT "$GITHUB_ENTERPRISE_PAT"
[ -n "$ADDONS_REPO" ]          && set_env ADDONS_REPO          "$ADDONS_REPO"
c_ok ".env generado (revisa otros valores con: nano .env)"

# -----------------------------------------------------------------------------
# 6) Secrets PostgreSQL
# -----------------------------------------------------------------------------
c_info "Generando secrets de PostgreSQL"
mkdir -p secret
[ -s secret/odoo_pg_password.txt ]   || openssl rand -base64 32 > secret/odoo_pg_password.txt
[ -s secret/postgresql_password.txt ]|| openssl rand -base64 32 > secret/postgresql_password.txt
c_ok "Secrets listos"

# -----------------------------------------------------------------------------
# 7) Desplegar
# -----------------------------------------------------------------------------
if confirm "¿Ejecutar init.sh + first-deploy.sh ahora? (te hara mas preguntas)"; then
  ./scripts/init.sh "$AMBIENTE"
  ./scripts/first-deploy.sh "$AMBIENTE"
  c_info "Estado de contenedores"
  docker compose ps || true
  c_ok "Listo. Odoo deberia estar en: http://<IP_DEL_SERVIDOR>:${ODOO_PORT}"
  echo "Logs:    docker compose logs -f odoo"
else
  c_warn "Despliegue omitido. Cuando quieras: cd $PROJECT_DIR && ./scripts/init.sh $AMBIENTE && ./scripts/first-deploy.sh $AMBIENTE"
fi

# -----------------------------------------------------------------------------
# 8) Webhook (opcional)
# -----------------------------------------------------------------------------
if confirm "¿Instalar webhook server con pm2 (auto-deploy de addons)?"; then
  ./scripts/install-webhook.sh "$AMBIENTE"
  pm2 status || true
fi
