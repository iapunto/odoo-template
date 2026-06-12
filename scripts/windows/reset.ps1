[CmdletBinding()]
param(
    [switch]$Force
)

. (Join-Path $PSScriptRoot "common.ps1")

Set-ProjectLocation
Assert-DockerDesktop

if (-not $Force) {
    $answer = Read-Host "This deletes local Docker volumes and database data. Type RESET to continue"
    if ($answer -ne "RESET") {
        Write-Host "Reset cancelled."
        exit 0
    }
}

Invoke-Native docker compose down -v
Write-Host "Local Docker containers and volumes deleted. Local .env, conf and secrets were preserved."
