Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$script:ProjectDir = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$script:EnvFile = Join-Path $script:ProjectDir ".env"

function Write-Utf8NoBom {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string[]]$Lines
    )

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllLines($Path, $Lines, $encoding)
}

function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [Parameter(ValueFromRemainingArguments = $true)]
        [string[]]$Arguments
    )

    & $FilePath @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed ($LASTEXITCODE): $FilePath $($Arguments -join ' ')"
    }
}

function Assert-Command {
    param([Parameter(Mandatory = $true)][string]$Name)

    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required command '$Name' was not found."
    }
}

function Assert-DockerDesktop {
    Assert-Command "docker"
    Invoke-Native docker version --format "{{.Server.Version}}"
    Invoke-Native docker compose version
}

function Get-EnvValues {
    $values = @{}

    if (-not (Test-Path $script:EnvFile)) {
        return $values
    }

    foreach ($line in Get-Content $script:EnvFile) {
        if ($line -match "^\s*#" -or $line -notmatch "=") {
            continue
        }

        $key, $value = $line -split "=", 2
        $values[$key.Trim()] = $value
    }

    return $values
}

function Set-EnvValue {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [AllowEmptyString()][string]$Value
    )

    $lines = if (Test-Path $script:EnvFile) { @(Get-Content $script:EnvFile) } else { @() }
    $updated = $false

    for ($index = 0; $index -lt $lines.Count; $index++) {
        if ($lines[$index] -match "^$([regex]::Escape($Key))=") {
            $lines[$index] = "$Key=$Value"
            $updated = $true
        }
    }

    if (-not $updated) {
        $lines += "$Key=$Value"
    }

    Write-Utf8NoBom $script:EnvFile $lines
}

function Read-Default {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [AllowEmptyString()][string]$DefaultValue
    )

    $answer = Read-Host "$Prompt [$DefaultValue]"
    if ([string]::IsNullOrWhiteSpace($answer)) {
        return $DefaultValue
    }

    return $answer.Trim()
}

function Read-Secret {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [AllowEmptyString()][string]$CurrentValue
    )

    $suffix = if ([string]::IsNullOrWhiteSpace($CurrentValue)) { "" } else { " (leave empty to keep current value)" }
    $secureValue = Read-Host "$Prompt$suffix" -AsSecureString
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureValue)

    try {
        $plainValue = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }

    if ([string]::IsNullOrWhiteSpace($plainValue)) {
        return $CurrentValue
    }

    return $plainValue
}

function Get-ValueOrDefault {
    param(
        [AllowNull()][AllowEmptyString()][string]$Value,
        [AllowEmptyString()][string]$DefaultValue
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $DefaultValue
    }

    return $Value
}

function Ensure-Directory {
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $path = Join-Path $script:ProjectDir $RelativePath
    if (-not (Test-Path $path)) {
        New-Item -ItemType Directory -Path $path | Out-Null
    }
}

function Ensure-Secret {
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $path = Join-Path $script:ProjectDir $RelativePath
    if (Test-Path $path) {
        $currentValue = (Get-Content $path -Raw).Trim()
        if ($currentValue -and $currentValue -ne "CHANGE_ME_GENERATE_WITH_OPENSSL_RAND_BASE64_32") {
            return
        }
    }

    $bytes = New-Object byte[] 32
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
    [System.IO.File]::WriteAllText($path, [Convert]::ToBase64String($bytes))
}

function Ensure-OdooConf {
    param(
        [Parameter(Mandatory = $true)][string]$HttpPort,
        [AllowEmptyString()][string]$AdminPassword
    )

    $path = Join-Path $script:ProjectDir "conf\odoo.conf"
    $lines = if (Test-Path $path) {
        @(Get-Content $path)
    } else {
        @(
            "[options]",
            "http_port = $HttpPort",
            "addons_path = /mnt/extra-addons/custom,/mnt/extra-addons/enterprise",
            "data_dir = /var/lib/odoo",
            "log_level = info",
            "logfile = /var/log/odoo/odoo.log"
        )
    }

    if (-not [string]::IsNullOrWhiteSpace($AdminPassword)) {
        $updated = $false
        for ($index = 0; $index -lt $lines.Count; $index++) {
            if ($lines[$index] -match "^\s*admin_passwd\s*=") {
                $lines[$index] = "admin_passwd = $AdminPassword"
                $updated = $true
            }
        }

        if (-not $updated) {
            $lines += "admin_passwd = $AdminPassword"
        }
    }

    Write-Utf8NoBom $path $lines
}

function Protect-LocalConfig {
    foreach ($path in @("conf/odoo.conf", "secret/odoo_pg_password.txt", "secret/postgresql_password.txt")) {
        & git ls-files --error-unmatch $path *> $null
        if ($LASTEXITCODE -eq 0) {
            Invoke-Native git update-index --skip-worktree $path
        }
    }
}

function Wait-PostgresqlHealthy {
    param([int]$TimeoutSeconds = 180)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        $containerId = (& docker compose ps -q postgresql).Trim()
        if ($LASTEXITCODE -eq 0 -and $containerId) {
            $health = (& docker inspect --format "{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}" $containerId).Trim()
            if ($LASTEXITCODE -eq 0 -and $health -eq "healthy") {
                Write-Host "PostgreSQL is healthy."
                return
            }
        }

        Write-Host "Waiting for PostgreSQL..."
        Start-Sleep -Seconds 3
    }

    throw "PostgreSQL did not become healthy within $TimeoutSeconds seconds."
}

function Set-ProjectLocation {
    Set-Location $script:ProjectDir
}
