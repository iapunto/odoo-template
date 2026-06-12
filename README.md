# Odoo Deployment Template

Repositorio base de infraestructura para despliegue de instancias Odoo en entornos Docker, desarrollado por Zublime.

Este template proporciona una solución estandarizada para desplegar instancias Odoo 18 y 19 con CI/CD automatizado, integración de addons personalizados y enterprise, y configuración multi-ambiente (dev/test/main).

---

## Tabla de Contenidos

1. [Requisitos Previos](#requisitos-previos)
2. [Configuración Inicial](#configuración-inicial)
3. [Despliegue Local](#despliegue-local)
4. [Despliegue en VMs](#despliegue-en-vms)
5. [Configuración CI/CD](#configuración-cicd)
6. [Webhooks para Auto-Deploy de Addons](#webhooks-para-auto-deploy-de-addons)
7. [Solución de Problemas](#solución-de-problemas)

---

## Requisitos Previos

### En tu máquina local

- Git
- Docker
- docker compose (plugin v2)

### En las VMs de despliegue

- Docker
- docker compose (plugin v2)
- Git
- Curl
- OpenSSL
- Acceso SSH

---

## Configuración Inicial

### Paso 1: Clonar el repositorio con nombre del cliente

Clona el repositorio usando el formato `odoo-[cliente]-[ambiente]`:

```bash
# Ejemplo para cliente "empresa1" en ambiente dev
git clone https://github.com/zublimemx/odoo-deployment-template.git odoo-empresa1-dev
cd odoo-empresa1-dev

# Ejemplo para cliente "empresa1" en ambiente test
git clone https://github.com/zublimemx/odoo-deployment-template.git odoo-empresa1-test
cd odoo-empresa1-test

# Ejemplo para cliente "empresa1" en ambiente main
git clone https://github.com/zublimemx/odoo-deployment-template.git odoo-empresa1-main
cd odoo-empresa1-main
```

**Formato del nombre del directorio:** `odoo-[nombre-cliente]-[ambiente]`

- `nombre-cliente`: Identificador único del cliente (ej: empresa1, cliente2)
- `ambiente`: dev, test, o main

Este nombre se usará automáticamente como `COMPOSE_PROJECT_NAME` en Docker Compose.

### Paso 2: Configurar GitHub PAT

1. Ve a GitHub Settings → Developer settings → Personal access tokens → Tokens (classic)
2. Genera un nuevo token con permisos de `read` a `repositories`
3. Copia el token generado

### Paso 3: Configurar archivos de ambiente

Edita los archivos `.env.dev`, `.env.test` y `.env.main` con tus valores:

```bash
# Ejemplo para .env.dev
nano .env.dev
```

Configura estas variables esenciales:

- `GITHUB_PAT`: Tu Personal Access Token de GitHub
- `ADDONS_REPO`: URL del repositorio raíz de addons del cliente. Este repo puede contener módulos directos, carpetas con módulos y submódulos recursivos.
- `ODOO_VERSION`: Versión de Odoo a usar (`18.0` o `19.0`)
- `ADDONS_BRANCH`: Rama real del repo de addons para este ambiente (ej: `dev`, `test`, `18.0-test`, `19.0-test`)
- `ENTERPRISE_REPO`: `https://github.com/odoo/enterprise.git`
- `ENTERPRISE_BRANCH`: Rama de Enterprise correspondiente a `ODOO_VERSION` (`18.0` o `19.0`)
- `ODOO_HTTP_PORT`: Puerto HTTP (8069 para dev/main, 8070 para test)
- Los passwords de PostgreSQL se generan en archivos de `secret/` si no existen o siguen como placeholder

### Paso 4: Generar secrets de PostgreSQL

```bash
openssl rand -base64 32 > secret/odoo_pg_password.txt
openssl rand -base64 32 > secret/postgresql_password.txt
```

### Paso 5: Ejecutar script de inicialización (opcional)

```bash
./scripts/init.sh dev
```

Este script verifica dependencias y configura el entorno automáticamente.

---

## Despliegue Local

Para instalaciones locales en Windows con Docker Desktop, usa la [guia dedicada](docs/windows-local-setup.md).

### Paso 1: Copiar archivo de ambiente

```bash
cp .env.dev .env
```

### Paso 2: Editar configuración local

```bash
nano .env
```

Ajusta los valores según necesites para desarrollo local.

### Paso 3: Levantar contenedores

```bash
docker compose up -d
```

### Paso 4: Verificar estado

```bash
docker compose ps
docker compose logs -f odoo
```

### Paso 5: Acceder a Odoo

Abre tu navegador en: `http://localhost:8069`

---

## Despliegue en VMs

### Paso 1: Preparar la VM

1. Crea la VM correspondiente al ambiente (dev, test, o main)
2. Ingresa a la VM manualmente
3. Instala las dependencias necesarias:
   - Docker
   - docker compose (plugin v2)
   - Git
   - Curl
   - OpenSSL
   - Node.js y npm (para pm2)

### Paso 2: Clonar el repositorio en la VM

```bash
# Clona el repo con el nombre del cliente y ambiente
git clone https://github.com/zublimemx/odoo-deployment-template.git odoo-cliente-dev
cd odoo-cliente-dev

# O para test
git clone https://github.com/zublimemx/odoo-deployment-template.git odoo-cliente-test
cd odoo-cliente-test

# O para main
git clone https://github.com/zublimemx/odoo-deployment-template.git odoo-cliente-main
cd odoo-cliente-main
```

**Formato del nombre del directorio:** `odoo-[nombre-cliente]-[ambiente]`

- `nombre-cliente`: Identificador único del cliente (ej: empresa1, cliente2)
- `ambiente`: dev, test, o main

### Paso 3: Ejecutar inicialización (opcional)

Si es la primera vez en esta VM, ejecuta el script de inicialización:

```bash
./scripts/init.sh dev
# o
./scripts/init.sh test
# o
./scripts/init.sh main
```

Este script:

- Verifica que todas las dependencias estén instaladas
- Genera los secrets necesarios
- Configura el archivo `.env` correspondiente al ambiente
- Extrae `CLIENTE` y `AMBIENTE` del nombre del directorio
- Configura nombres de contenedores dinámicamente como `[servicio]-[cliente]-[ambiente]`:
  - `odoo-[cliente]-[ambiente]`
  - `postgresql-[cliente]-[ambiente]`
  - `webhook-[cliente]-[ambiente]`
- Crea los directorios necesarios
- Ofrece instalar el webhook server con pm2

### Paso 4: Ejecutar despliegue

Desde dentro del directorio del proyecto en la VM:

```bash
# Ejecutar despliegue para el ambiente correspondiente
./scripts/first-deploy.sh dev
# o
./scripts/first-deploy.sh test
# o
./scripts/first-deploy.sh main
```

Este script:

- Configura el archivo `.env` correspondiente al ambiente
- Configura `COMPOSE_PROJECT_NAME` basado en el nombre del directorio actual
- Configura nombres de contenedores con formato `[servicio]-[cliente]-[ambiente]`:
  - `odoo-[cliente]-[ambiente]`
  - `postgresql-[cliente]-[ambiente]`
  - `webhook-[cliente]-[ambiente]`
- Genera los secrets necesarios
- Levanta los contenedores Docker
- Instala el webhook server con pm2
- El entrypoint.sh clonará automáticamente los repos de addons y enterprise del cliente

Para redeploys disparados por webhook se usa:

```bash
./scripts/redeploy.sh test
```

`redeploy.sh` no detiene PostgreSQL ni elimina redes/volúmenes; solo reconstruye/recrea Odoo para que el entrypoint actualice repos, submódulos y módulos.

### Paso 5: Verificar despliegue

```bash
# Verificar estado de contenedores
docker compose ps

# Ver logs de Odoo
docker co logs -f odoo

# Ver logs del webhook server
pm2 logs odoo-webhook-odoo-cliente-dev
```

---

## Configuración CI/CD

**Nota:** El flujo de CI/CD se ejecuta dentro de cada VM, no desde fuera. Los workflows de GitHub Actions pueden automatizar el proceso de despliegue ejecutando comandos SSH dentro de las VMs.

### Paso 1: Configurar GitHub Secrets

En tu repositorio de GitHub, agrega estos secrets:

**Secrets para conexión SSH:**

- `SSH_PRIVATE_KEY`: Llave SSH privada para acceso a VMs
- `VM_USER`: Usuario SSH (ej: `root` o `ubuntu`)
- `VM_HOST_SHARED`: Host de VM compartida (dev + test)
- `VM_HOST_MAIN`: Host de VM producción (main exclusiva)

### Paso 2: Entender el flujo de trabajo

- **Commit a rama `dev`**: Build + Deploy automático a VM Shared (puerto 8069)
- **Merge a rama `test`**: Build + Deploy automático a VM Shared (puerto 8070)
- **Merge a rama `main`**: Build + Deploy automático a VM Production (puerto 8069)

### Paso 3: Verificar pipelines

Los pipelines se ejecutan automáticamente en:

- `.github/workflow/ci-dev.yml` - Para rama dev
- `.github/workflow/ci.yml` - Para ramas test y main

---

## Webhooks para Auto-Deploy de Addons

El template incluye un servidor webhook que permite que los commits en los repositorios de addons custom disparen actualizaciones automáticas de Odoo.

**Importante**: El webhook server debe ejecutarse fuera del docker-compose (en la VM) con pm2 para mayor robustez y estabilidad.

### Instalación del Webhook Server con pm2

El webhook server se encuentra en el directorio `webhook-server/` del repo pero debe instalarse fuera de docker-compose.

**Paso 1:** Configurar variables de entorno

En los archivos `.env.*`, configura:

```bash
# Puerto del webhook (diferente por ambiente para evitar conflictos)
WEBHOOK_PORT=3000  # dev: 3000, test: 3001, main: 3002

# Secreto para validar firmas de webhooks de GitHub
WEBHOOK_SECRET=
```

**Importante**: Genera un secreto seguro:

```bash
openssl rand -base64 32
```

Si `WEBHOOK_SECRET` queda vacío, `init.sh` o `install-webhook.sh` lo generan automáticamente y lo guardan en `.env`.

**Paso 2:** Instalar webhook server con pm2

```bash
# Para ambiente dev
./scripts/install-webhook.sh dev

# Para ambiente test
./scripts/install-webhook.sh test

# Para ambiente main
./scripts/install-webhook.sh main
```

El script automáticamente:

- Instala pm2 si no está presente
- Instala dependencias del webhook server
- Inicia el servidor con pm2
- Configura para iniciar en el boot

**Paso 3:** Verificar instalación

```bash
# Ver estado
pm2 status

# Ver logs
pm2 logs odoo-webhook-dev

# Health check
curl http://localhost:3000/health
```

### Cómo Funciona

1. El servidor webhook escucha en un puerto configurable (3000-3002 según ambiente)
2. Cuando hay un commit en un repo de addons, GitHub envía un webhook al servidor
3. El servidor valida la firma del webhook y determina el ambiente basado en la rama
4. Ejecuta `docker compose restart odoo` para actualizar los repos de addons
5. Odoo actualiza automáticamente los repos al reiniciar gracias al entrypoint.sh

### Configurar Webhooks en GitHub

Para cada repositorio de addons custom:

1. Ve al repositorio en GitHub
2. Settings → Webhooks → Add webhook
3. Configura:
   - **Payload URL**: `http://vm-host:3000/webhook` (reemplaza vm-host y puerto)
   - **Content type**: `application/json`
   - **Secret**: El valor de `WEBHOOK_SECRET` del ambiente correspondiente
   - **Events**: Selecciona "Push" events
4. Click en "Add webhook"

**Ejemplo de configuración:**

| Ambiente | VM                        | Puerto Webhook | URL Webhook                                     | Rama Addons |
| -------- | ------------------------- | -------------- | ----------------------------------------------- | ----------- |
| dev      | vm-shared.example.com     | 3000           | `http://vm-shared.example.com:3000/webhook`     | dev         |
| test     | vm-shared.example.com     | 3001           | `http://vm-shared.example.com:3001/webhook`     | test        |
| main     | vm-production.example.com | 3002           | `http://vm-production.example.com:3002/webhook` | main        |

### Mapeo de Ramas a Ambientes

El webhook server ya no asume que la rama se llama igual que el ambiente. Cada ambiente escucha la rama configurada en `.env`:

```bash
AMBIENTE=test
ADDONS_BRANCH=19.0-test
WEBHOOK_DEPLOY_BRANCH=19.0-test
```

Si `WEBHOOK_DEPLOY_BRANCH` queda vacío, el webhook usa `ADDONS_BRANCH`. Si el commit llega desde otra rama (ej: `feature/new-module`), no dispara deploy.

### Estructura del Repositorio de Addons

El flujo principal clona un solo `ADDONS_REPO`. Ese repo puede tener módulos físicos y submódulos en varios niveles:

```text
addons-cliente/
  sale_custom/__manifest__.py
  verticales/
    ps_base/
      account_tools/__manifest__.py
      submodulo_extra/
        stock_tools/__manifest__.py
```

En cada arranque, el entrypoint inicializa submódulos con `git submodule update --init --recursive` y luego busca todos los `__manifest__.py` para construir el `addons_path` automáticamente.

Por defecto, los submódulos traen la última revisión de la rama remota configurada:

```bash
SUBMODULE_UPDATE_MODE=remote
```

Este modo es el adecuado cuando el webhook también está configurado en los repositorios de submódulos. Si necesitas despliegues estrictamente reproducibles, puedes fijar los commits del repo raíz:

```bash
SUBMODULE_UPDATE_MODE=pinned
```

En modo `pinned`, si haces push directo a un submódulo, el deploy no tomará ese commit hasta que el repo raíz actualice y publique el puntero del submódulo. En modo `remote`, el deploy ejecuta `git submodule update --init --recursive --remote`.

### Webhooks para Submódulos

GitHub no dispara un webhook del repo raíz cuando hay un push dentro de un repositorio usado como submódulo. Si `ADDONS_REPO` apunta a `pserp-global` y los módulos viven como submódulos, configura el mismo webhook en:

- `pserp-global`
- Cada repositorio listado en `.gitmodules`, o un webhook de organización que cubra esos repositorios

Todos pueden apuntar al mismo endpoint del ambiente:

```bash
http://vm-host:3001/webhook
```

Usa el mismo `WEBHOOK_SECRET`, evento `push`, y asegúrate de que el push llegue a la rama configurada:

```bash
WEBHOOK_DEPLOY_BRANCH=19.0-test
SUBMODULE_UPDATE_MODE=remote
AUTO_UPGRADE=true
UPDATE_MODULES_MODE=all
```

Con esa combinación, un push a un submódulo en `19.0-test` dispara `redeploy.sh`, el entrypoint trae la última revisión remota del submódulo y luego ejecuta `-u all`.

### Preservar Configuración Existente

En servidores ya instalados puedes evitar que el deploy regenere archivos locales sensibles o ya ajustados:

```bash
PRESERVE_ODOO_CONF=true
PRESERVE_SECRETS=true
```

Con `PRESERVE_ODOO_CONF=true`, `redeploy.sh` conserva `conf/odoo.conf` y el entrypoint conserva `/etc/odoo/odoo.conf` si ya existe. Con `PRESERVE_SECRETS=true`, los scripts de deploy no regeneran archivos dentro de `secret/`.

### Actualización de Módulos en Redeploy

Cuando `AUTO_UPGRADE=true`, el contenedor ejecuta la actualización de módulos antes de iniciar el servidor Odoo:

```bash
odoo -c /etc/odoo/odoo.conf -d <base-de-datos> -u <modulos> --stop-after-init
```

El modo por defecto actualiza todos los módulos instalados en cada redeploy:

```bash
AUTO_UPGRADE=true
UPDATE_MODULES_MODE=all
```

Con `UPDATE_MODULES_MODE=all`, el entrypoint ejecuta `-u all` aunque un `.env` antiguo todavía tenga `AUTO_UPGRADE=false`, para respetar la intención explícita de actualizar todo.

Si necesitas optimizar la actualización, puedes cambiar a:

```bash
UPDATE_MODULES_MODE=changed
```

En ese modo, cuando `AUTO_UPGRADE=true`, el entrypoint compara el commit anterior contra el nuevo, detecta rutas modificadas, las cruza contra los `__manifest__.py` encontrados y ejecuta `-u modulo_a,modulo_b`. Si hubo cambios pero no se pueden mapear con seguridad a módulos concretos, cae a `-u all`.

También puedes forzar comportamientos:

```bash
UPDATE_MODULES_MODE=all
UPDATE_MODULES_MODE=none
UPDATE_MODULES_LIST=sale_custom,stock_custom
```

### Comandos útiles de pm2

```bash
# Ver estado
pm2 status

# Ver logs en tiempo real
pm2 logs odoo-webhook-dev

# Reiniciar
pm2 restart odoo-webhook-dev

# Detener
pm2 stop odoo-webhook-dev

# Eliminar
pm2 delete odoo-webhook-dev
```

---

## Solución de Problemas

### Contenedor no inicia

```bash
# Ver logs
docker compose logs odoo

# Ver estado
docker compose ps

# Reiniciar
docker compose restart odoo
```

### Error de conexión a PostgreSQL

Verifica que el contenedor postgresql esté saludable:

```bash
docker compose logs postgresql
docker compose ps
```

### Error al clonar repositorios

Verifica que el GITHUB_PAT esté configurado correctamente en el archivo `.env` y que tenga permisos de lectura a los repositorios.

### Puertos en conflicto

En la VM Shared, asegúrate de que:

- dev use puerto 8069
- test use puerto 8070
- PostgreSQL de test use puerto 5433

### Permisos denegados en Docker

```bash
# Agregar usuario al grupo docker
sudo usermod -aG docker $USER
newgrp docker
```

---

## Arquitectura de Ambientes

| Ambiente | VM                   | Puerto HTTP | Puerto PostgreSQL | Trigger           |
| -------- | -------------------- | ----------- | ----------------- | ----------------- |
| dev      | Shared               | 8069        | 5432              | Commit a rama dev |
| test     | Shared               | 8070        | 5433              | Merge a rama test |
| main     | Production exclusiva | 8069        | 5432              | Merge a rama main |

---

## Configuración de Puertos

Todos los puertos son configurables en los archivos `.env.*`:

- `ODOO_HTTP_PORT`: Puerto HTTP principal (interfaz web)
- `ODOO_XMLRPC_PORT`: Puerto XMLRPC para API
- `ODOO_LONGP_PORT`: Puerto Longpolling (notificaciones tiempo real)
- `PG_PORT`: Puerto PostgreSQL (acceso externo a DB)

Esto facilita la configuración de proxy reverse externo.

---

## Notas Importantes

- Los repositorios de addons se clonan automáticamente en cada deploy
- Los volúmenes de datos persisten entre deploys
- PostgreSQL crea automáticamente usuario y DB de Odoo en el primer inicio
- Los contenedores se reinician automáticamente (`restart: unless-stopped`)
- Los logs se guardan en el directorio `log/`
- Este repositorio no contiene lógica de negocio ni módulos funcionales

---

## Licencia

Este proyecto está licenciado bajo la Licencia MIT - ver archivo [LICENSE](LICENSE) para detalles.

---

## Soporte

Para preguntas o problemas relacionados con este template, contacta al equipo de Zublime.
