[CmdletBinding()]
param()

. (Join-Path $PSScriptRoot "common.ps1")

Set-ProjectLocation
Assert-DockerDesktop
Invoke-Native docker compose stop
Write-Host "Local Odoo environment stopped. Data volumes were preserved."
