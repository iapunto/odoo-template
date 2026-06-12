# Entorno Local Windows con Docker Desktop

Esta guia permite levantar Odoo localmente en Windows usando los mismos contenedores Linux del servidor. El flujo es manual: no usa CI/CD, webhook ni PM2.

## Requisitos

- Windows 10 u 11.
- Docker Desktop iniciado y configurado para usar contenedores Linux.
- Git para Windows.
- PowerShell 5.1 o superior.
- Acceso a los repositorios privados de addons.
- Acceso a `odoo/enterprise` si el entorno usa Enterprise.

## Aislamiento por Directorio

Usa un directorio independiente por ambiente. Cada clon conserva su propio `.env`, secretos, contenedores, volumen de PostgreSQL y puerto HTTP.

Ejemplo para desarrollo:

```powershell
git clone <repo-template> odoo-local-dev
cd odoo-local-dev
```

Ejemplo para QA:

```powershell
git clone <repo-template> odoo-local-qa
cd odoo-local-qa
```

Puedes ejecutar ambos ambientes al mismo tiempo si eliges puertos distintos durante la configuracion.

## Configuracion Inicial

Permite scripts PowerShell locales para la terminal actual:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
```

Ejecuta:

```powershell
.\scripts\windows\init.ps1
```

El asistente solicita:

- Nombre local del ambiente.
- Rama de addons, por ejemplo `19.0-dev` o `19.0-test`.
- URL del repositorio raiz de addons.
- PAT de GitHub para addons y submodulos.
- PAT de GitHub Enterprise.
- Puertos HTTP, XMLRPC, longpolling y PostgreSQL.
- Contrasena maestra local de Odoo para administrar bases de datos.

El PAT queda guardado solamente en `.env`, que no debe subirse a Git.

El script configura:

```text
SUBMODULE_UPDATE_MODE=remote
AUTO_UPGRADE=true
UPDATE_MODULES_MODE=all
PRESERVE_ODOO_CONF=true
PRESERVE_SECRETS=true
```

Tambien genera secretos locales de PostgreSQL y configura `conf/odoo.conf`. En ejecuciones posteriores conserva la configuracion existente, incluido `admin_passwd`. Los archivos sensibles trackeados como placeholders quedan marcados localmente con `skip-worktree` para que no aparezcan en `git status`.

## Despliegue Manual

Para actualizar el entorno y levantarlo:

```powershell
.\scripts\windows\deploy.ps1
```

El script:

1. Valida que Docker Desktop responda.
2. Ejecuta `git pull --ff-only` sobre el template.
3. Construye la imagen de Odoo.
4. Levanta PostgreSQL.
5. Espera a que PostgreSQL este saludable.
6. Recrea Odoo.
7. El entrypoint actualiza addons, submodulos, Enterprise y modulos instalados con `-u all`.

Para omitir el build cuando no cambio la imagen:

```powershell
.\scripts\windows\deploy.ps1 -SkipBuild
```

Para conservar cambios locales sobre el propio template y omitir su `git pull`:

```powershell
.\scripts\windows\deploy.ps1 -SkipTemplatePull
```

## Logs

```powershell
docker compose ps
docker compose logs -f odoo
docker compose logs --tail=120 postgresql
```

## Detener Sin Borrar Datos

```powershell
.\scripts\windows\stop.ps1
```

## Reinicio Destructivo Local

Este comando elimina contenedores y volumenes locales, incluida la base de datos:

```powershell
.\scripts\windows\reset.ps1
```

El script exige escribir `RESET`. Conserva `.env`, `conf/` y `secret/`.

## Flujo Recomendado

Desarrolladores:

```text
ADDONS_BRANCH=19.0-dev
ODOO_HTTP_PORT=8069
PG_PORT=5432
```

QA:

```text
ADDONS_BRANCH=19.0-test
ODOO_HTTP_PORT=8070
PG_PORT=5433
```

## Solucion de Problemas

Si Docker Desktop no esta iniciado:

```text
Required command 'docker' was not found.
```

o:

```text
Command failed: docker version
```

Inicia Docker Desktop y vuelve a ejecutar el script.

Si PostgreSQL no llega a estado saludable:

```powershell
docker compose logs --tail=120 postgresql
```

Si GitHub rechaza el acceso a addons o Enterprise, revisa los PAT guardados en `.env`.
