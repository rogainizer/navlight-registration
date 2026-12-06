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
    [string]::IsNullOrEmpty([string]$settings.Database.Password)) {
    throw "The host app settings must contain the local MySQL root credentials with a non-empty password and the database name."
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

function Invoke-HostMySql {
    param([string]$Sql, [string]$FailureMessage)

    $ErrorActionPreference = "Continue"
    $output = @($Sql | & $mysqlPath --no-defaults --protocol=TCP --host=127.0.0.1 --port=$port --user=root --default-character-set=utf8mb4 2>&1)
    if ($LASTEXITCODE -ne 0) {
        $details = ($output | ForEach-Object {
            $message = $_.ToString()
            if (-not [string]::IsNullOrEmpty($env:MYSQL_PWD)) {
                $message = $message.Replace($env:MYSQL_PWD.Replace("'", "''"), "[redacted]").Replace($env:MYSQL_PWD, "[redacted]")
            }
            $message
        }) -join [Environment]::NewLine
        throw "$FailureMessage (MySQL exit code $LASTEXITCODE). $details"
    }
}

function Enable-SessionRemoteRoot {
    param([string]$Password, [ref]$AccountCreated)

    $escapedPassword = $Password.Replace("'", "''")
    try {
        $sql = "SET SESSION sql_mode = CONCAT(@@sql_mode, ',NO_BACKSLASH_ESCAPES');`nCREATE USER 'root'@'%' IDENTIFIED BY '$escapedPassword';"
        Invoke-HostMySql -Sql $sql -FailureMessage "Could not create the temporary remote root account. An existing 'root'@'%' account may need to be inspected; it was not intentionally modified"
        $AccountCreated.Value = $true
        Invoke-HostMySql -Sql "GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION;" -FailureMessage "Could not grant privileges to the temporary remote root account"
    }
    finally {
        $sql = $null
        $escapedPassword = $null
    }
}

function Select-HostNetworkProfile {
    param([string]$Server)

    $profiles = @(Get-NetConnectionProfile -ErrorAction Stop)
    if ($profiles.Count -eq 0) {
        throw "No connected network profiles were found. Connect the host to the client network and retry."
    }
    $localAddresses = @(Get-NetIPAddress -ErrorAction Stop)
    try {
        $serverAddresses = @([System.Net.Dns]::GetHostAddresses($Server) | ForEach-Object { $_.ToString() })
    }
    catch {
        Write-Host "Could not resolve configured host '$Server'. Select the host network manually."
        $serverAddresses = @()
    }

    $matches = @()
    for ($i = 0; $i -lt $profiles.Count; $i++) {
        $profile = $profiles[$i]
        $addresses = @($localAddresses | Where-Object { $_.InterfaceIndex -eq $profile.InterfaceIndex } |
            ForEach-Object { $_.IPAddress })
        Write-Host ("{0}. {1} ({2}), {3}, addresses: {4}" -f ($i + 1), $profile.InterfaceAlias, $profile.Name, $profile.NetworkCategory, ($addresses -join ", "))
        if (@($addresses | Where-Object { $serverAddresses -contains $_ }).Count -gt 0) {
            $matches += $profile
        }
    }

    if ($matches.Count -eq 1) {
        Write-Host "Using the network matching configured host '$Server'."
        return $matches[0]
    }
    if ($profiles.Count -eq 1) {
        Write-Host "Using the only connected network; verify that '$Server' is its address."
        return $profiles[0]
    }

    $choice = Read-Host "Enter the number of the network used by the client PCs (or Q to cancel)"
    $number = 0
    if (-not [int]::TryParse($choice, [ref]$number) -or $number -lt 1 -or $number -gt $profiles.Count) {
        throw "No valid host network was selected; no network profile was changed."
    }
    return $profiles[$number - 1]
}

function Enable-HostPrivateNetwork {
    param([object]$Profile, [ref]$RestoreProfile)

    if ($Profile.NetworkCategory -eq "Private") {
        Write-Host "The selected host network is already Private."
        return
    }
    if ($Profile.NetworkCategory -ne "Public") {
        throw "Network '$($Profile.Name)' has profile '$($Profile.NetworkCategory)' and cannot be changed to Private by this script. Check domain or network policy."
    }
    if ([string]::IsNullOrWhiteSpace([string]$Profile.InstanceID)) {
        throw "The selected network has no profile identifier; its original settings cannot be restored safely."
    }

    Write-Host "Changing this network to Private affects Windows firewall rules for other applications, not just Navlight."
    Write-Host "The Navlight database rule allows the local subnet on all Private network interfaces."
    $confirmation = Read-Host "Type YES to temporarily set '$($Profile.Name)' on '$($Profile.InterfaceAlias)' to Private"
    if ($confirmation -ne "YES") {
        throw "Network profile change was not confirmed; the host session was not started."
    }

    $RestoreProfile.Value = [pscustomobject]@{
        InstanceID = [string]$Profile.InstanceID
        Name = [string]$Profile.Name
        InterfaceIndex = [uint32]$Profile.InterfaceIndex
        OriginalCategory = "Public"
    }
    Set-NetConnectionProfile -InterfaceIndex $Profile.InterfaceIndex -NetworkCategory Private -ErrorAction Stop
    $current = @(Get-NetConnectionProfile -InterfaceIndex $Profile.InterfaceIndex -ErrorAction Stop)
    if ($current.Count -ne 1 -or $current[0].InstanceID -ne $RestoreProfile.Value.InstanceID -or
        $current[0].NetworkCategory -ne "Private") {
        throw "The selected network was not confirmed as Private. Check its profile before retrying."
    }
    Write-Host "The selected network is Private for this host session."
}

function Restore-HostNetworkProfile {
    param([object]$OriginalProfile)

    $current = @(Get-NetConnectionProfile -ErrorAction Stop | Where-Object {
        $_.InstanceID -eq $OriginalProfile.InstanceID
    })
    if ($current.Count -ne 1 -or $current[0].InterfaceIndex -ne $OriginalProfile.InterfaceIndex) {
        throw "The original network '$($OriginalProfile.Name)' is no longer on the selected interface. Check and restore its Public profile manually."
    }
    if ($current[0].NetworkCategory -eq $OriginalProfile.OriginalCategory) {
        return
    }
    if ($current[0].NetworkCategory -ne "Private") {
        throw "The network profile was changed during the session; it was not overwritten. Check it manually."
    }
    Set-NetConnectionProfile -InterfaceIndex $OriginalProfile.InterfaceIndex -NetworkCategory $OriginalProfile.OriginalCategory -ErrorAction Stop
    $restored = @(Get-NetConnectionProfile -InterfaceIndex $OriginalProfile.InterfaceIndex -ErrorAction Stop)
    if ($restored.Count -ne 1 -or $restored[0].InstanceID -ne $OriginalProfile.InstanceID -or
        $restored[0].NetworkCategory -ne $OriginalProfile.OriginalCategory) {
        throw "The original network profile could not be verified. Check it manually."
    }
    Write-Host "Restored network '$($OriginalProfile.Name)' to $($OriginalProfile.OriginalCategory)."
}

$serverProcess = $null
$ruleName = "NavlightMultiUserMySQL-" + [Guid]::NewGuid().ToString("N")
$ruleCreated = $false
$originalServer = [string]$settings.Database.Server
$restoreServer = $false
$restoreNetworkProfile = $null
$remoteRootCreated = $false
$previousMysqlPassword = $env:MYSQL_PWD
$previousOutputEncoding = $OutputEncoding
$sessionReady = $false
$sessionError = $null

try {
    $hostNetworkProfile = Select-HostNetworkProfile -Server $originalServer
    Enable-HostPrivateNetwork -Profile $hostNetworkProfile -RestoreProfile ([ref]$restoreNetworkProfile)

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

    $env:MYSQL_PWD = [string]$settings.Database.Password
    $OutputEncoding = New-Object System.Text.UTF8Encoding $false
    Enable-SessionRemoteRoot -Password ([string]$settings.Database.Password) -AccountCreated ([ref]$remoteRootCreated)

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
    Write-Host "user 'root', and the host's root password. The host network must use the Private profile."
    Write-Host "WARNING: Root has full database administration access and connections are unencrypted."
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
    if ($ruleCreated) {
        try {
            Remove-NetFirewallRule -Name $ruleName -ErrorAction Stop
        }
        catch {
            $cleanupErrors += "Firewall rule '$ruleName': $($_.Exception.Message)"
        }
    }
    if ($remoteRootCreated) {
        try {
            $listeners = @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
            if ($listeners.Count -eq 0 -or @($listeners | Where-Object { -not (Test-ServerProcess -ProcessId $_.OwningProcess) }).Count -gt 0) {
                throw "The started MySQL server does not exclusively own port $port. Inspect the temporary 'root'@'%' account manually."
            }
            $env:MYSQL_PWD = [string]$settings.Database.Password
            Invoke-HostMySql -Sql "DROP USER 'root'@'%';" -FailureMessage "Could not remove the temporary remote root account; inspect it manually"
            $remoteRootCreated = $false
        }
        catch {
            $cleanupErrors += "Remote root account: $($_.Exception.Message)"
        }
    }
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
    if ($restoreNetworkProfile) {
        try {
            Restore-HostNetworkProfile -OriginalProfile $restoreNetworkProfile
        }
        catch {
            $cleanupErrors += "Network profile: $($_.Exception.Message)"
        }
    }
    $env:MYSQL_PWD = $previousMysqlPassword
    $OutputEncoding = $previousOutputEncoding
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
