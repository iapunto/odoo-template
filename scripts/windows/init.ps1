[CmdletBinding()]
param()

. (Join-Path $PSScriptRoot "common.ps1")

Set-ProjectLocation
Assert-Command "git"
Assert-DockerDesktop

if (-not (Test-Path $script:EnvFile)) {
    Copy-Item ".env.example" ".env"
}

$current = Get-EnvValues
$defaultName = Split-Path $script:ProjectDir -Leaf
$projectName = Read-Default "Local environment name" (Get-ValueOrDefault $current["COMPOSE_PROJECT_NAME"] $defaultName)
$addonsBranch = Read-Default "Addons branch" (Get-ValueOrDefault $current["ADDONS_BRANCH"] "19.0-dev")
$addonsRepo = Read-Default "Root addons repository URL" (Get-ValueOrDefault $current["ADDONS_REPO"] "https://github.com/zublimemx/pserp-global.git")
$githubPat = Read-Secret "GitHub PAT for addons and submodules" (Get-ValueOrDefault $current["GITHUB_PAT"] "")
$enterprisePat = Read-Secret "GitHub PAT for Odoo Enterprise" (Get-ValueOrDefault $current["GITHUB_ENTERPRISE_PAT"] "")
$httpPort = Read-Default "Odoo HTTP port" (Get-ValueOrDefault $current["ODOO_HTTP_PORT"] "8069")
$xmlrpcPort = Read-Default "Odoo XMLRPC port" (Get-ValueOrDefault $current["ODOO_XMLRPC_PORT"] "8071")
$longpollingPort = Read-Default "Odoo longpolling port" (Get-ValueOrDefault $current["ODOO_LONGP_PORT"] "8072")
$postgresqlPort = Read-Default "PostgreSQL host port" (Get-ValueOrDefault $current["PG_PORT"] "5432")
$adminPassword = Read-Secret "Odoo master password for database management" ""

if ([string]::IsNullOrWhiteSpace($githubPat)) {
    throw "GITHUB_PAT is required to update private addons repositories."
}

foreach ($directory in @("addons", "enterprise", "conf", "log", "secret", "init-scripts")) {
    Ensure-Directory $directory
}

Ensure-Secret "secret\odoo_pg_password.txt"
Ensure-Secret "secret\postgresql_password.txt"
Ensure-OdooConf $httpPort $adminPassword

Set-EnvValue "COMPOSE_PROJECT_NAME" $projectName
Set-EnvValue "ODOO_CONTAINER_NAME" "$projectName-odoo"
Set-EnvValue "PG_CONTAINER_NAME" "$projectName-postgresql"
Set-EnvValue "ODOO_PG_HOST" "$projectName-postgresql"
Set-EnvValue "ODOO_PG_PORT" "5432"
Set-EnvValue "ODOO_PG_USER" "odoo"
Set-EnvValue "ODOO_PG_DBNAME" "odoo"
Set-EnvValue "ODOO_PG_PASSWORD_FILE" "/run/secrets/odoo_pg_password"
Set-EnvValue "PG_VERSION" "16"
Set-EnvValue "PG_USER" "postgres"
Set-EnvValue "PG_DBNAME" "postgres"
Set-EnvValue "PG_DATA_DIR" "/var/lib/postgresql/data"
Set-EnvValue "PG_PASSWORD_FILE" "/run/secrets/postgresql_password"
Set-EnvValue "ADDONS_REPO" $addonsRepo
Set-EnvValue "ADDONS_BRANCH" $addonsBranch
Set-EnvValue "SUBMODULE_UPDATE_MODE" "remote"
Set-EnvValue "AUTO_UPGRADE" "true"
Set-EnvValue "UPDATE_MODULES_MODE" "all"
Set-EnvValue "PRESERVE_ODOO_CONF" "true"
Set-EnvValue "PRESERVE_SECRETS" "true"
Set-EnvValue "GITHUB_PAT" $githubPat
Set-EnvValue "GITHUB_ENTERPRISE_PAT" $enterprisePat
Set-EnvValue "ODOO_HTTP_PORT" $httpPort
Set-EnvValue "ODOO_XMLRPC_PORT" $xmlrpcPort
Set-EnvValue "ODOO_LONGP_PORT" $longpollingPort
Set-EnvValue "PG_PORT" $postgresqlPort
Protect-LocalConfig

Write-Host ""
Write-Host "Windows local environment configured."
Write-Host "Run: .\scripts\windows\deploy.ps1"
