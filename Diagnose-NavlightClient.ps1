[CmdletBinding()]
param(
    [string]$SettingsPath = (Join-Path $PSScriptRoot "appsettings.json"),
    [string]$MySqlClientPath,
    [ValidateRange(1, 30)]
    [int]$TimeoutSeconds = 5
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $SettingsPath -PathType Leaf)) {
    throw "Settings file not found: $SettingsPath. Pass -SettingsPath with the path to the client app's appsettings.json."
}

try {
    $settings = Get-Content -LiteralPath $SettingsPath -Raw | ConvertFrom-Json
}
catch {
    throw "Could not read the client settings as JSON. Check the file format and permissions."
}

$database = $settings.Database
$port = 0
if (-not $database -or [string]::IsNullOrWhiteSpace([string]$database.Server) -or
    [string]::IsNullOrWhiteSpace([string]$database.Database) -or
    [string]::IsNullOrWhiteSpace([string]$database.User) -or
    $null -eq $database.Password -or
    -not [int]::TryParse([string]$database.Port, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
    throw "The client settings must contain a database server, valid port, database name, user and password."
}

$server = ([string]$database.Server).Trim()
Write-Output "Navlight client connection diagnostic"
Write-Output "Configured server: $server"
Write-Output "Configured port: $port"
Write-Output "Configured database: $($database.Database)"
Write-Output "Configured user: $($database.User)"
Write-Output "The database password is not displayed."

if ($database.User -eq "root") {
    Write-Output "WARNING: Root has full database administration access; Navlight database connections are unencrypted."
}

try {
    $profiles = @(Get-NetConnectionProfile -ErrorAction Stop)
    if ($profiles.Count -eq 0) {
        Write-Output "Network profiles: none reported."
    }
    foreach ($profile in $profiles) {
        Write-Output "Client network: $($profile.InterfaceAlias), profile $($profile.NetworkCategory), IPv4 $($profile.IPv4Connectivity)"
    }
}
catch {
    Write-Output "WARNING: Could not inspect client network profiles: $($_.Exception.Message)"
}

try {
    $localAddresses = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
        Where-Object { $_.IPAddress -notlike "127.*" -and $_.AddressState -eq "Preferred" })
    if ($localAddresses.Count -eq 0) {
        Write-Output "Client IPv4 addresses: none reported."
    }
    foreach ($localAddress in $localAddresses) {
        Write-Output "Client IPv4: $($localAddress.IPAddress)/$($localAddress.PrefixLength) on $($localAddress.InterfaceAlias)"
    }
}
catch {
    Write-Output "WARNING: Could not inspect client IPv4 addresses: $($_.Exception.Message)"
}

try {
    $addresses = @([System.Net.Dns]::GetHostAddresses($server))
}
catch {
    throw "DNS lookup failed for '$server': $($_.Exception.Message). Check the configured host name or IP address."
}
if ($addresses.Count -eq 0) {
    throw "DNS lookup returned no addresses for '$server'. Check the configured host name or IP address."
}
if (@($addresses | Where-Object { [System.Net.IPAddress]::IsLoopback($_) }).Count -eq $addresses.Count) {
    Write-Output "WARNING: This address points to the client itself, not a separate host PC."
}

$reachable = $false
foreach ($address in $addresses) {
    $client = New-Object System.Net.Sockets.TcpClient($address.AddressFamily)
    try {
        $connection = $client.BeginConnect($address, $port, $null, $null)
        if (-not $connection.AsyncWaitHandle.WaitOne([TimeSpan]::FromSeconds($TimeoutSeconds))) {
            Write-Output "TCP ${address}:$port : timed out"
            continue
        }
        $client.EndConnect($connection)
        Write-Output "TCP ${address}:$port : reachable"
        $reachable = $true
    }
    catch {
        Write-Output "TCP ${address}:$port : failed ($($_.Exception.Message))"
    }
    finally {
        $client.Close()
        if ($connection) {
            $connection.AsyncWaitHandle.Close()
            $connection = $null
        }
    }
}

if (-not $reachable) {
    throw "The client could not reach the configured database port. Check the host IP and port, that the host script is still running, the host's Private network profile and firewall rule, and local network connectivity. The host firewall rule permits only the local subnet."
}

if ([string]::IsNullOrWhiteSpace($MySqlClientPath)) {
    $mysqlCommand = Get-Command mysql.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($mysqlCommand) {
        $MySqlClientPath = $mysqlCommand.Source
    }
}
elseif (-not (Test-Path -LiteralPath $MySqlClientPath -PathType Leaf)) {
    throw "The specified MySQL client was not found: $MySqlClientPath"
}

if ([string]::IsNullOrWhiteSpace($MySqlClientPath)) {
    Write-Output "TCP connectivity succeeded, but database authentication was NOT tested: mysql.exe was not found."
    Write-Output "To test login too, install a MySQL command-line client and rerun with -MySqlClientPath pointing to mysql.exe."
    return
}

Write-Output "Testing database login with mysql.exe..."
$previousPassword = [Environment]::GetEnvironmentVariable("MYSQL_PWD", "Process")
try {
    [Environment]::SetEnvironmentVariable("MYSQL_PWD", [string]$database.Password, "Process")
    & $MySqlClientPath --no-defaults --protocol=TCP --ssl-mode=DISABLED "--host=$server" "--port=$port" "--user=$($database.User)" `
        "--database=$($database.Database)" "--connect-timeout=$TimeoutSeconds" --batch --skip-column-names `
        "--execute=SELECT 1"
    if ($LASTEXITCODE -ne 0) {
        throw "MySQL login or database access failed with exit code $LASTEXITCODE. Check the error above, the client account, password and database name."
    }
}
finally {
    [Environment]::SetEnvironmentVariable("MYSQL_PWD", $previousPassword, "Process")
}
Write-Output "Database authentication and access succeeded."
