[CmdletBinding()]
param(
    [int]$AppProcessId,
    [string]$StatusFile
)

$ErrorActionPreference = "Stop"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this script from a PowerShell window opened as Administrator."
}

$databaseRoot = $PSScriptRoot
$installRoot = Split-Path -Parent $databaseRoot
$settingsPath = Join-Path $installRoot "Navlight.Registration.App\appsettings.json"
$mysqlPath = Join-Path $databaseRoot "mysql\bin\mysqld.exe"
foreach ($path in @($settingsPath, $mysqlPath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required host firewall path not found: $path"
    }
}

$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
if ($settings.InstallationMode -ne "HostAndClient" -or
    $settings.Database.Server -ne [Environment]::MachineName) {
    throw "Set Navlight to Host mode and apply the configuration before opening the host firewall."
}
if ($AppProcessId -le 0) {
    $appProcesses = @(Get-Process -Name "Navlight.Registration.App" -ErrorAction SilentlyContinue)
    if ($appProcesses.Count -ne 1) {
        throw "Start Navlight in Host mode before opening the firewall."
    }
    $AppProcessId = $appProcesses[0].Id
}

$port = 0
if (-not [int]::TryParse([string]$settings.Database.Port, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
    throw "The database port in appsettings.json is invalid."
}

function Test-HostAppSession {
    param(
        [int]$ProcessId,
        [string]$ConfigurationPath
    )

    if (-not (Get-Process -Id $ProcessId -ErrorAction SilentlyContinue)) {
        return $false
    }

    $currentSettings = Get-Content -LiteralPath $ConfigurationPath -Raw | ConvertFrom-Json
    return $currentSettings.InstallationMode -eq "HostAndClient" -and
        $currentSettings.Database.Server -eq [Environment]::MachineName
}

function Select-HostNetworkProfile {
    param([string]$Server)

    $profiles = @(Get-NetConnectionProfile -ErrorAction Stop)
    if ($profiles.Count -eq 0) {
        throw "No connected network profiles were found. Connect the host to the client network and retry."
    }

    $localAddresses = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop)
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
        throw "No valid host network was selected."
    }
    return $profiles[$number - 1]
}

function New-HostFirewallRule {
    param(
        [object]$Profile,
        [string]$RuleName,
        [string]$MySqlPath,
        [int]$Port
    )

    $firewallProfile = switch ([string]$Profile.NetworkCategory) {
        "Public" { "Public" }
        "Private" { "Private" }
        "DomainAuthenticated" { "Domain" }
        default { throw "Unsupported network profile '$($Profile.NetworkCategory)'." }
    }
    $interfaceAlias = [string]$Profile.InterfaceAlias
    if ([string]::IsNullOrWhiteSpace($interfaceAlias) -or $interfaceAlias.IndexOfAny([char[]]'*?[]') -ge 0) {
        throw "The selected network interface name cannot be used safely for the firewall rule."
    }

    New-NetFirewallRule -Name $RuleName -DisplayName "Navlight MySQL (port $Port)" `
        -Enabled True -Direction Inbound -Action Allow -Profile $firewallProfile -Protocol TCP `
        -LocalPort $Port -RemoteAddress "192.168.1.0/24" -InterfaceAlias $interfaceAlias `
        -Program $MySqlPath -ErrorAction Stop | Out-Null
}

$ruleName = "NavlightMultiUserMySQL-$AppProcessId"
$ruleCreated = $false
try {
    if (Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue) {
        throw "A Navlight firewall session is already active for app process $AppProcessId."
    }
    if (-not (Test-HostAppSession -ProcessId $AppProcessId -ConfigurationPath $settingsPath)) {
        throw "Navlight is no longer running in Host mode."
    }

    $profile = Select-HostNetworkProfile -Server ([string]$settings.Database.Server)
    Write-Host "Opening the MySQL firewall rule on '$($profile.InterfaceAlias)' for the Host session."
    Write-Host "The database is started and stopped by Navlight. The network profile will not be changed."
    New-HostFirewallRule -Profile $profile -RuleName $ruleName -MySqlPath $mysqlPath -Port $port
    $ruleCreated = $true
    if (-not [string]::IsNullOrWhiteSpace($StatusFile)) {
        [IO.File]::WriteAllText($StatusFile, "READY")
    }
    Write-Host "Host firewall is open. Keep this window open while Navlight is in Host mode."

    while (Test-HostAppSession -ProcessId $AppProcessId -ConfigurationPath $settingsPath) {
        Start-Sleep -Seconds 2
    }
}
catch {
    if (-not [string]::IsNullOrWhiteSpace($StatusFile)) {
        [IO.File]::WriteAllText($StatusFile, "ERROR`r`n$($_.Exception)")
    }
    throw
}
finally {
    if ($ruleCreated) {
        Remove-NetFirewallRule -Name $ruleName -ErrorAction Stop
        Write-Host "Host firewall rule removed."
    }
}
