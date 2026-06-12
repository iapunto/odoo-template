[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$SkipTemplatePull
)

. (Join-Path $PSScriptRoot "common.ps1")

Set-ProjectLocation
Assert-DockerDesktop

if (-not (Test-Path $script:EnvFile)) {
    throw "Missing .env. Run .\scripts\windows\init.ps1 first."
}

if (-not $SkipTemplatePull) {
    Write-Host "Updating deployment template..."
    Invoke-Native git pull --ff-only
}

if (-not $SkipBuild) {
    Write-Host "Building Odoo image..."
    Invoke-Native docker compose build odoo
}

Write-Host "Starting PostgreSQL..."
Invoke-Native docker compose up -d postgresql
Wait-PostgresqlHealthy

Write-Host "Recreating Odoo. The entrypoint updates addons, submodules and installed modules..."
Invoke-Native docker compose up -d --no-deps --force-recreate odoo

$envValues = Get-EnvValues
$httpPort = $envValues["ODOO_HTTP_PORT"]
Write-Host ""
Write-Host "Deploy started. Odoo: http://localhost:$httpPort"
Write-Host "Follow logs: docker compose logs -f odoo"
