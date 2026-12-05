[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this script from a PowerShell window opened as Administrator."
}

$databaseRoot = $PSScriptRoot
$installRoot = Split-Path -Parent $databaseRoot
$settingsPath = Join-Path $installRoot "Navlight.Registration.App\appsettings.json"
$mysqlRoot = Join-Path $databaseRoot "mysql"
$dataRoot = Join-Path $databaseRoot "data"
$mysqldPath = Join-Path $mysqlRoot "bin\mysqld.exe"
$mysqlPath = Join-Path $mysqlRoot "bin\mysql.exe"
$mysqlAdminPath = Join-Path $mysqlRoot "bin\mysqladmin.exe"

foreach ($path in @($settingsPath, $mysqldPath, $mysqlPath, $mysqlAdminPath, $dataRoot)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required host installation path not found: $path"
    }
}

$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
if (-not $settings.Database -or $settings.Database.User -ne "root" -or
    [string]::IsNullOrWhiteSpace($settings.Database.Database) -or
    [string]::IsNullOrWhiteSpace($settings.Database.Server) -or
    $null -eq $settings.Database.Password) {
    throw "The host app settings must contain the local MySQL root credentials and database name."
}
$port = 0
if (-not [int]::TryParse([string]$settings.Database.Port, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
    throw "The database port in appsettings.json is invalid."
}
if (Get-Process -Name "Navlight.Registration.App" -ErrorAction SilentlyContinue) {
    throw "Close Navlight Registration before running this script, then reopen it after setup."
}
if (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue) {
    throw "Port $port is already in use. Stop the existing database before starting a multi-user host session."
}

$clientPassword = Read-Host "Choose the password for the navlight client account" -AsSecureString
$plainClientPassword = (New-Object System.Management.Automation.PSCredential "navlight", $clientPassword).GetNetworkCredential().Password
if ([string]::IsNullOrWhiteSpace($plainClientPassword) -or $plainClientPassword -match '[^\x20-\x7e]') {
    throw "The client password must not be empty and must contain only printable ASCII characters."
}

function Write-AppSettings {
    param([object]$Value)

    $temporaryPath = Join-Path (Split-Path -Parent $settingsPath) (".appsettings-" + [Guid]::NewGuid().ToString("N") + ".tmp")
    $backupPath = "$temporaryPath.bak"
    try {
        $json = $Value | ConvertTo-Json -Depth 20
        [IO.File]::WriteAllText($temporaryPath, $json, (New-Object System.Text.UTF8Encoding $false))
        [IO.File]::Replace($temporaryPath, $settingsPath, $backupPath)
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath) {
            Remove-Item -LiteralPath $temporaryPath -Force
        }
        if (Test-Path -LiteralPath $backupPath) {
            Remove-Item -LiteralPath $backupPath -Force
        }
    }
}

function Test-ServerProcess {
    param([uint32]$ProcessId)

    for ($depth = 0; $depth -lt 32 -and $ProcessId -ne 0; $depth++) {
        if ($ProcessId -eq $serverProcess.Id) {
            return $true
        }
        $processInfo = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $ProcessId" -ErrorAction Stop
        if (-not $processInfo -or $processInfo.ParentProcessId -eq $ProcessId) {
            return $false
        }
        $ProcessId = $processInfo.ParentProcessId
    }
    return $false
}

$serverProcess = $null
$ruleName = "NavlightMultiUserMySQL-" + [Guid]::NewGuid().ToString("N")
$ruleCreated = $false
$originalServer = [string]$settings.Database.Server
$restoreServer = $false
$previousMysqlPassword = $env:MYSQL_PWD
$previousOutputEncoding = $OutputEncoding
$sessionReady = $false
$sessionError = $null

try {
    Write-Host "Starting the host MySQL server on port $port..."
    $serverProcess = Start-Process -FilePath $mysqldPath -WorkingDirectory $databaseRoot -WindowStyle Hidden -ArgumentList @(
        "--basedir=`"$mysqlRoot`"",
        "--datadir=`"$dataRoot`"",
        "--port=$port"
    ) -PassThru

    $deadline = (Get-Date).AddSeconds(30)
    do {
        Start-Sleep -Milliseconds 500
        $serverProcess.Refresh()
        if ($serverProcess.HasExited) {
            throw "MySQL exited before it started. Check the MySQL error log in $dataRoot."
        }
        $listeners = @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
    } while ($listeners.Count -eq 0 -and (Get-Date) -lt $deadline)
    if ($listeners.Count -eq 0) {
        throw "MySQL did not start listening on port $port within 30 seconds."
    }
    foreach ($listener in $listeners) {
        if (-not (Test-ServerProcess -ProcessId $listener.OwningProcess)) {
            throw "Port $port is in use by another process (PID $($listener.OwningProcess))."
        }
    }
    if (-not ($listeners | Where-Object { $_.LocalAddress -ne "127.0.0.1" -and $_.LocalAddress -ne "::1" })) {
        throw "MySQL is listening only on loopback; configure it to listen on the LAN before continuing."
    }

    $databaseName = $settings.Database.Database.Replace('`', '``')
    $escapedPassword = $plainClientPassword.Replace("'", "''")
    $sql = @"
SET SESSION sql_mode = CONCAT(@@sql_mode, ',NO_BACKSLASH_ESCAPES');
USE ``$databaseName``;
CREATE USER IF NOT EXISTS 'navlight'@'%' IDENTIFIED BY '$escapedPassword';
ALTER USER 'navlight'@'%' IDENTIFIED BY '$escapedPassword';
GRANT SELECT, INSERT, UPDATE, DELETE ON ``$databaseName``.* TO 'navlight'@'%';
"@
    $env:MYSQL_PWD = [string]$settings.Database.Password
    $OutputEncoding = New-Object System.Text.UTF8Encoding $false
    $sql | & $mysqlPath --protocol=TCP --host=127.0.0.1 --port=$port --user=root --default-character-set=utf8mb4
    if ($LASTEXITCODE -ne 0) {
        throw "MySQL client account setup failed with exit code $LASTEXITCODE."
    }
    $plainClientPassword = $null
    $escapedPassword = $null
    $sql = $null

    if ($originalServer -ne "localhost") {
        $settings.Database.Server = "localhost"
        $restoreServer = $true
        Write-AppSettings -Value $settings
    }

    New-NetFirewallRule -Name $ruleName -DisplayName "Navlight MySQL (port $port)" `
        -Enabled True -Direction Inbound -Action Allow -Profile Private -Protocol TCP `
        -LocalPort $port -RemoteAddress LocalSubnet | Out-Null
    $ruleCreated = $true
    $sessionReady = $true

    Write-Host "Multi-user host server is running on port $port."
    Write-Host "Configure each client with the host's reserved IP, database '$($settings.Database.Database)',"
    Write-Host "user 'navlight', and the password you entered. The host network must use the Private profile."
    Write-Host "Keep this window open while clients are connected."

    do {
        Read-Host "Close Navlight on both PCs, then press Enter to stop the server" | Out-Null
        $appRunning = Get-Process -Name "Navlight.Registration.App" -ErrorAction SilentlyContinue
        if ($appRunning) {
            Write-Host "Close Navlight Registration on this host before stopping the server."
        }
    } while ($appRunning)
}
catch {
    $sessionError = $_
    throw
}
finally {
    $cleanupErrors = @()
    if ($serverProcess) {
        try {
            $serverProcess.Refresh()
            $listeners = @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
            $ownedListeners = @($listeners | Where-Object { Test-ServerProcess -ProcessId $_.OwningProcess })
            if ($ownedListeners.Count -gt 0) {
                if ($ownedListeners.Count -ne $listeners.Count) {
                    throw "The started MySQL process does not exclusively own port $port. Stop it manually."
                }
                Write-Host "Stopping the host MySQL server..."
                $env:MYSQL_PWD = [string]$settings.Database.Password
                & $mysqlAdminPath --protocol=TCP --host=127.0.0.1 --port=$port --user=root shutdown
                if ($LASTEXITCODE -ne 0 -or -not $serverProcess.WaitForExit(10000)) {
                    throw "MySQL could not be stopped. Stop the host database manually."
                }
            }
            elseif (-not $serverProcess.HasExited) {
                throw "The started MySQL process is still running but is not listening on port $port. Stop it manually."
            }
        }
        catch {
            $cleanupErrors += "Database shutdown: $($_.Exception.Message)"
        }
    }
    if ($ruleCreated) {
        try {
            Remove-NetFirewallRule -Name $ruleName -ErrorAction Stop
        }
        catch {
            $cleanupErrors += "Firewall rule '$ruleName': $($_.Exception.Message)"
        }
    }
    if ($restoreServer) {
        try {
            $currentSettings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
            if (-not $currentSettings.Database) {
                throw "The database settings are missing; they were not overwritten."
            }
            if ($currentSettings.Database.Server -eq $originalServer) {
                $restoreServer = $false
            }
            elseif ($currentSettings.Database.Server -ne "localhost") {
                throw "The database server setting was changed during the session; it was not overwritten."
            }
            else {
                $currentSettings.Database.Server = $originalServer
                Write-AppSettings -Value $currentSettings
            }
        }
        catch {
            $cleanupErrors += "Host app settings: $($_.Exception.Message)"
        }
    }
    $env:MYSQL_PWD = $previousMysqlPassword
    $OutputEncoding = $previousOutputEncoding
    $plainClientPassword = $null
    $escapedPassword = $null
    $sql = $null
    if ($cleanupErrors.Count -gt 0) {
        if ($sessionError) {
            $cleanupErrors = @("Session error: $($sessionError.Exception.Message)") + $cleanupErrors
        }
        throw "Multi-user host cleanup failed:`n$($cleanupErrors -join "`n")"
    }
    if ($sessionReady) {
        Write-Host "Multi-user host server stopped and temporary settings restored."
    }
}
