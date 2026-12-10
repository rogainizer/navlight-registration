[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet("ClientOnly", "HostAndClient", "SingleUser")]
    [string]$InstallMode = "SingleUser",
    [string]$InstallRoot,
    [string]$DatabaseServer = "",
    [int]$DatabasePort = 3306,
    [string]$DatabaseName = "navlight-registration",
    [string]$DatabaseUser = "root",
    [SecureString]$DatabasePassword = (ConvertTo-SecureString "root" -AsPlainText -Force),
    [string]$MySqlZipPath,
    [string]$MySqlDownloadUrl = "https://dev.mysql.com/get/Downloads/MySQL-8.0/mysql-8.0.42-winx64.zip",
    [switch]$ConfigureStaticIp,
    [string]$AdapterName,
    [string]$IPAddress,
    [ValidateRange(1, 32)]
    [int]$PrefixLength = 24,
    [string]$DefaultGateway,
    [string[]]$DnsServers = @(),
    [switch]$NonInteractive,
    [switch]$OverwriteConfirmed,
    [switch]$DownloadMySqlAutomatically
)

$ErrorActionPreference = "Stop"

function Read-RequiredValue {
    param(
        [string]$Prompt,
        [string]$DefaultValue
    )

    while ($true) {
        $displayPrompt = if ([string]::IsNullOrWhiteSpace($DefaultValue)) { $Prompt } else { "$Prompt [$DefaultValue]" }
        $value = Read-Host $displayPrompt
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            return $value.Trim()
        }

        if (-not [string]::IsNullOrWhiteSpace($DefaultValue)) {
            return $DefaultValue
        }
    }
}

function Read-YesNo {
    param(
        [string]$Prompt,
        [bool]$DefaultValue = $false
    )

    $defaultSuffix = if ($DefaultValue) { "Y/n" } else { "y/N" }
    while ($true) {
        $answer = Read-Host "$Prompt [$defaultSuffix]"
        if ([string]::IsNullOrWhiteSpace($answer)) {
            return $DefaultValue
        }

        switch ($answer.Trim().ToLowerInvariant()) {
            "y" { return $true }
            "yes" { return $true }
            "n" { return $false }
            "no" { return $false }
        }
    }
}

function Read-ValueWithDefault {
    param(
        [string]$Prompt,
        [string]$DefaultValue
    )

    $displayPrompt = if ([string]::IsNullOrWhiteSpace($DefaultValue)) { $Prompt } else { "$Prompt [$DefaultValue]" }
    $value = Read-Host $displayPrompt
    if ([string]::IsNullOrWhiteSpace($value)) {
        return $DefaultValue
    }

    return $value.Trim()
}

function Test-Administrator {
    $currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($currentIdentity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-PathUnderRoot {
    param(
        [string]$Path,
        [string]$RootPath
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($RootPath)) {
        return $false
    }

    $normalizedPath = [System.IO.Path]::GetFullPath($Path).TrimEnd('\\')
    $normalizedRoot = [System.IO.Path]::GetFullPath($RootPath).TrimEnd('\\')

    return $normalizedPath.StartsWith($normalizedRoot, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-PlainText {
    param([SecureString]$Value)

    $credential = New-Object System.Management.Automation.PSCredential "unused", $Value
    return $credential.GetNetworkCredential().Password
}

function Ensure-Directory {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path | Out-Null
    }
}

function Remove-ExistingInstallation {
    param(
        [string]$InstallRoot,
        [int]$DatabasePort
    )

    $targetAppDir = Join-Path $InstallRoot "Navlight.Registration.App"
    $targetDatabaseDir = Join-Path $InstallRoot "Database"
    $settingsPath = Join-Path $targetAppDir "appsettings.json"
    $stopMySqlScript = Join-Path $targetDatabaseDir "stop-mysql.ps1"

    if ((Test-Path -LiteralPath $settingsPath -PathType Leaf) -and
        (Test-Path -LiteralPath $stopMySqlScript -PathType Leaf)) {
        $existingSettings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
        $existingDatabase = $existingSettings.Database
        $existingPort = $DatabasePort
        $parsedPort = 0
        if ($existingDatabase -and [int]::TryParse([string]$existingDatabase.Port, [ref]$parsedPort) -and
            $parsedPort -ge 1 -and $parsedPort -le 65535) {
            $existingPort = $parsedPort
        }

        $existingPassword = [string]$existingDatabase.Password
        $securePassword = ConvertTo-SecureString $existingPassword -AsPlainText -Force
        & $stopMySqlScript -RootPassword $securePassword -Port $existingPort
    }

    foreach ($existingPath in @($targetAppDir, $targetDatabaseDir)) {
        if (Test-Path -LiteralPath $existingPath -PathType Container) {
            Remove-Item -LiteralPath $existingPath -Recurse -Force -ErrorAction Stop
        }
    }
}

function Install-ApplicationFiles {
    param([string]$SourceAppDir, [string]$TargetAppDir, [string]$InstallRoot)

    $entriesPath = Join-Path $TargetAppDir "Entries.xlsx"
    $backupPath = $null
    if ([IO.File]::Exists($entriesPath)) {
        $candidate = Join-Path $InstallRoot (".navlight-entries-" + [Guid]::NewGuid().ToString("N") + ".bak")
        [IO.File]::Copy($entriesPath, $candidate, $false)
        $backupPath = $candidate
    }

    $replacementError = $null
    try {
        if (Test-Path -LiteralPath $TargetAppDir) {
            Remove-Item -LiteralPath $TargetAppDir -Recurse -Force -ErrorAction Stop
        }
        Copy-Item -Path $SourceAppDir -Destination $TargetAppDir -Recurse -ErrorAction Stop
    }
    catch {
        $replacementError = $_
        throw
    }
    finally {
        if ($backupPath) {
            try {
                Ensure-Directory -Path $TargetAppDir
                [IO.File]::Copy($backupPath, $entriesPath, $true)
            }
            catch {
                if ($replacementError) {
                    throw "Replacing application files failed: $($replacementError.Exception.Message) Could not restore the existing Entries.xlsx: $($_.Exception.Message) Its backup remains at '$backupPath'."
                }
                throw "Could not restore the existing Entries.xlsx. Its backup remains at '$backupPath'. $($_.Exception.Message)"
            }
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction Stop
        }
    }
}

function Get-PrimaryIPv4Address {
    $addresses = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object {
            $_.IPAddress -notlike '127.*' -and
            $_.IPAddress -notlike '169.254.*' -and
            $_.PrefixOrigin -ne 'WellKnown'
        } |
        Sort-Object -Property SkipAsSource, InterfaceMetric, IPAddress

    return ($addresses | Select-Object -First 1 -ExpandProperty IPAddress)
}

function Get-HostNetworkAddresses {
    foreach ($adapter in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($adapter.OperationalStatus -eq [Net.NetworkInformation.OperationalStatus]::Up -and
            $adapter.NetworkInterfaceType -ne [Net.NetworkInformation.NetworkInterfaceType]::Loopback) {
            foreach ($address in $adapter.GetIPProperties().UnicastAddresses) {
                if (-not [Net.IPAddress]::IsLoopback($address.Address)) {
                    $address.Address
                }
            }
        }
    }
}

function Assert-HostAddress {
    param([string]$Server)

    try {
        $resolved = @([Net.Dns]::GetHostAddresses($Server))
    }
    catch [System.Net.Sockets.SocketException] {
        throw "Host install stopped. Cannot resolve '$Server': $($_.Exception.Message)"
    }

    $local = @(Get-HostNetworkAddresses)
    foreach ($address in $resolved) {
        if (-not [Net.IPAddress]::IsLoopback($address) -and @($local | Where-Object { $_.Equals($address) }).Count -gt 0) {
            return
        }
    }

    $addresses = if ($local.Count -eq 0) { "(none)" } else { ($local | ForEach-Object { $_.ToString() }) -join ", " }
    throw "Host install stopped. '$Server' does not resolve to an active network address on this PC. Choose a host computer name that client PCs can resolve. Current addresses: $addresses."
}

function Get-PrimaryNetworkInfo {
    $address = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object {
            $_.IPAddress -notlike '127.*' -and
            $_.IPAddress -notlike '169.254.*' -and
            $_.PrefixOrigin -ne 'WellKnown'
        } |
        Sort-Object -Property SkipAsSource, InterfaceMetric, IPAddress |
        Select-Object -First 1

    if (-not $address) {
        return $null
    }

    $adapter = Get-NetAdapter -InterfaceIndex $address.InterfaceIndex -ErrorAction SilentlyContinue
    return [pscustomobject]@{
        IPAddress      = $address.IPAddress
        InterfaceAlias = $address.InterfaceAlias
        MacAddress     = if ($adapter) { $adapter.MacAddress } else { $null }
    }
}

function Write-AppSettings {
    param(
        [string]$Path,
        [string]$Server,
        [int]$Port,
        [string]$Name,
        [string]$User,
        [string]$Password,
        [string]$Mode
    )

    $settings = [ordered]@{
        InstallationMode = $Mode
        Database = [ordered]@{
            Server   = $Server
            Port     = $Port
            Database = $Name
            User     = $User
            Password = $Password
        }
    }

    $settings | ConvertTo-Json -Depth 5 | Set-Content -Path $Path -Encoding UTF8
}

function Install-Shortcut {
    param(
        [string]$ShortcutPath,
        [string]$TargetPath,
        [string]$WorkingDirectory,
        [string]$Arguments = "",
        [switch]$RunAsAdministrator
    )

    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = $TargetPath
    $shortcut.WorkingDirectory = $WorkingDirectory
    $shortcut.Arguments = $Arguments
    $shortcut.Save()

    if ($RunAsAdministrator) {
        $bytes = [IO.File]::ReadAllBytes($ShortcutPath)
        if ($bytes.Length -lt 76 -or [BitConverter]::ToUInt32($bytes, 0) -ne 76) {
            throw "Invalid Windows shortcut: $ShortcutPath"
        }
        # Set the Shell Link RunAsUser flag while preserving the other link flags.
        $bytes[21] = $bytes[21] -bor 0x20
        [IO.File]::WriteAllBytes($ShortcutPath, $bytes)
    }
}

function Expand-MySqlArchive {
    param(
        [string]$ArchivePath,
        [string]$DestinationPath
    )

    $extractRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("navlight-mysql-" + [Guid]::NewGuid().ToString("N"))
    try {
        Expand-Archive -LiteralPath $ArchivePath -DestinationPath $extractRoot -Force

        $mysqlFolder = Get-ChildItem -LiteralPath $extractRoot -Directory | Select-Object -First 1
        if (-not $mysqlFolder) {
            throw "The MySQL archive did not contain a top-level directory."
        }

        Ensure-Directory -Path $DestinationPath
        Get-ChildItem -LiteralPath $DestinationPath -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
        Copy-Item -Path (Join-Path $mysqlFolder.FullName "*") -Destination $DestinationPath -Recurse -Force
    }
    finally {
        if (Test-Path -LiteralPath $extractRoot) {
            Remove-Item -LiteralPath $extractRoot -Recurse -Force
        }
    }
}

function Get-MySqlDownloadCandidates {
    param([string]$Uri)

    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Uri) -and $Uri -match '^https://dev\.mysql\.com/get/Downloads/MySQL-([0-9]+\.[0-9]+)/(.+)$') {
        $majorMinorVersion = $Matches[1]
        $archiveName = $Matches[2]
        $candidates.Add("https://cdn.mysql.com//archives/mysql-$majorMinorVersion/$archiveName")
    }

    if (-not [string]::IsNullOrWhiteSpace($Uri)) {
        $candidates.Add($Uri)
    }

    return $candidates
}

function Download-File {
    param(
        [string[]]$Uris,
        [string]$DestinationPath
    )

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $failures = @()
    foreach ($uri in $Uris) {
        try {
            Invoke-WebRequest -Uri $uri -OutFile $DestinationPath -ErrorAction Stop
            return $uri
        }
        catch {
            $failures += "${uri}: $($_.Exception.Message)"
        }
    }

    throw "Failed to download file. Attempts:`n$($failures -join "`n")"
}

if ([string]::IsNullOrWhiteSpace($InstallMode)) {
    $InstallMode = "SingleUser"
}

if ([string]::IsNullOrWhiteSpace($InstallRoot)) {
    if ($NonInteractive) {
        throw "InstallRoot is required when running with -NonInteractive."
    }
    else {
        $defaultInstallRoot = Join-Path (Get-Location).Path "NavlightRegistration"
        $InstallRoot = Read-ValueWithDefault -Prompt "Install folder" -DefaultValue $defaultInstallRoot
    }
}

if ($ConfigureStaticIp -or
    -not [string]::IsNullOrWhiteSpace($AdapterName) -or
    -not [string]::IsNullOrWhiteSpace($IPAddress) -or
    -not [string]::IsNullOrWhiteSpace($DefaultGateway) -or
    $DnsServers.Count -gt 0) {
    throw "This installer does not configure static IP addresses. Configure network settings separately and rerun without static IP parameters."
}

$requiresAdminForInstallRoot = Test-PathUnderRoot -Path $InstallRoot -RootPath $env:ProgramFiles
if (-not (Test-Administrator) -and $requiresAdminForInstallRoot) {
    throw "Install folder '$InstallRoot' is under Program Files. Choose a non-Program Files folder or rerun as Administrator."
}

$scriptRoot = $PSScriptRoot
$payloadRoot = Join-Path $scriptRoot "payload"
$sourceAppDir = Join-Path $payloadRoot "Navlight.Registration.App"
$sourceDatabaseDir = Join-Path $payloadRoot "Database"
$sourceSampleEntriesPath = Join-Path $payloadRoot "Samples\Entries.xlsx"

if (-not (Test-Path -LiteralPath $sourceAppDir)) {
    throw "The release payload was not found. Expected '$sourceAppDir'."
}

if ($InstallMode -eq "ClientOnly" -and [string]::IsNullOrWhiteSpace($DatabaseServer)) {
    if ($NonInteractive) {
        throw "DatabaseServer is required for ClientOnly mode when running with -NonInteractive."
    }
    else {
        $DatabaseServer = Read-RequiredValue -Prompt "Enter the host computer name" -DefaultValue ""
    }
}

$plainDatabasePassword = Get-PlainText -Value $DatabasePassword
$resolvedDatabaseServer = switch ($InstallMode) {
    "SingleUser" { "localhost" }
    "HostAndClient" {
        if ([string]::IsNullOrWhiteSpace($DatabaseServer)) { $env:COMPUTERNAME } else { $DatabaseServer }
    }
    default { $DatabaseServer }
}

if ($InstallMode -eq "HostAndClient") {
    $networkInfo = Get-PrimaryNetworkInfo
    if ($networkInfo) {
        Write-Host "Current host network details:"
        Write-Host "  Adapter: $($networkInfo.InterfaceAlias)"
        Write-Host "  Current IPv4: $($networkInfo.IPAddress)"
        if (-not [string]::IsNullOrWhiteSpace($networkInfo.MacAddress)) {
            Write-Host "  MAC address: $($networkInfo.MacAddress)"
        }
    }

    if ($NonInteractive) {
        if ([string]::IsNullOrWhiteSpace($resolvedDatabaseServer)) {
            throw "Host installs require a client-facing host name when running with -NonInteractive."
        }
    }
    else {
        $resolvedDatabaseServer = Read-ValueWithDefault -Prompt "Host computer name for other client PCs to use" -DefaultValue $resolvedDatabaseServer
        if ([string]::IsNullOrWhiteSpace($resolvedDatabaseServer)) {
            throw "Host installs require a client-facing host computer name."
        }

    }

    Write-Host "Checking that database host '$resolvedDatabaseServer' is an address of this PC..."
    Assert-HostAddress -Server $resolvedDatabaseServer
}

Ensure-Directory -Path $InstallRoot

$targetAppDir = Join-Path $InstallRoot "Navlight.Registration.App"
$targetDatabaseDir = Join-Path $InstallRoot "Database"
$targetEntryListsDir = Join-Path $targetAppDir "EntryLists"

if ((Test-Path -LiteralPath $targetAppDir -PathType Container) -or
    (Test-Path -LiteralPath $targetDatabaseDir -PathType Container)) {
    if ($NonInteractive) {
        if (-not $OverwriteConfirmed) {
            throw "An existing Navlight installation was found at '$InstallRoot'. Rerun with -OverwriteConfirmed only after confirming that its application files, database, and saved event data can be deleted."
        }
    }
    elseif (-not (Read-YesNo -Prompt "An existing Navlight installation was found at '$InstallRoot'. Continuing permanently deletes its application files, database, and saved event data. Continue?" -DefaultValue $false)) {
        throw "Installation cancelled. The existing installation was not changed."
    }

    if (-not $PSCmdlet.ShouldProcess($InstallRoot, "Delete existing Navlight application files and database")) {
        return
    }

    Remove-ExistingInstallation -InstallRoot $InstallRoot -DatabasePort $DatabasePort
}

if ($PSCmdlet.ShouldProcess($InstallRoot, "Install Navlight files")) {
    Install-ApplicationFiles -SourceAppDir $sourceAppDir -TargetAppDir $targetAppDir -InstallRoot $InstallRoot
}

Write-AppSettings -Path (Join-Path $targetAppDir "appsettings.json") -Server $resolvedDatabaseServer -Port $DatabasePort -Name $DatabaseName -User $DatabaseUser -Password $plainDatabasePassword -Mode $InstallMode

if ($InstallMode -in @("HostAndClient", "SingleUser")) {
    if (Test-Path -LiteralPath $sourceSampleEntriesPath) {
        Ensure-Directory -Path $targetEntryListsDir
        Copy-Item -LiteralPath $sourceSampleEntriesPath -Destination (Join-Path $targetEntryListsDir "Entries.xlsx") -Force
    }

    if ($PSCmdlet.ShouldProcess($targetDatabaseDir, "Install host database files")) {
        if (Test-Path -LiteralPath $targetDatabaseDir) {
            Remove-Item -LiteralPath $targetDatabaseDir -Recurse -Force
        }

        Copy-Item -Path $sourceDatabaseDir -Destination $targetDatabaseDir -Recurse
    }

    $targetMySqlDir = Join-Path $targetDatabaseDir "mysql"
    if (-not (Test-Path -LiteralPath (Join-Path $targetMySqlDir "bin\mysqld.exe"))) {
        $resolvedMySqlZipPath = $MySqlZipPath

        if ([string]::IsNullOrWhiteSpace($resolvedMySqlZipPath)) {
            $shouldDownloadMySql = if ($NonInteractive) { [bool]$DownloadMySqlAutomatically } else { Read-YesNo -Prompt "Download MySQL automatically during install" -DefaultValue $true }
            if ($shouldDownloadMySql) {
                $resolvedMySqlZipPath = Join-Path $env:TEMP "navlight-mysql.zip"
                $downloadCandidates = Get-MySqlDownloadCandidates -Uri $MySqlDownloadUrl
                Write-Host "Downloading MySQL archive..."
                $downloadUri = Download-File -Uris $downloadCandidates -DestinationPath $resolvedMySqlZipPath
                Write-Host "Downloaded MySQL archive from $downloadUri"
            }
            else {
                if ($NonInteractive) {
                    throw "MySqlZipPath is required in non-interactive host or single-user installs when -DownloadMySqlAutomatically is not set."
                }
                else {
                    $resolvedMySqlZipPath = Read-RequiredValue -Prompt "Path to MySQL ZIP archive" -DefaultValue ""
                }
            }
        }

        if (-not (Test-Path -LiteralPath $resolvedMySqlZipPath)) {
            throw "MySQL archive was not found at '$resolvedMySqlZipPath'."
        }

        Write-Host "Extracting MySQL archive..."
        Expand-MySqlArchive -ArchivePath $resolvedMySqlZipPath -DestinationPath $targetMySqlDir
    }

    $setupMySqlScript = Join-Path $targetDatabaseDir "setup-mysql.ps1"
    & $setupMySqlScript -RootPassword $DatabasePassword -Port $DatabasePort -SchemaPath (Join-Path $targetDatabaseDir "schema.sql")
    if ($LASTEXITCODE -ne 0) {
        throw "MySQL setup failed with exit code $LASTEXITCODE."
    }
}
else {
    Ensure-Directory -Path $targetDatabaseDir
    Copy-Item -LiteralPath (Join-Path $sourceDatabaseDir "ManageFirewall.ps1") -Destination (Join-Path $targetDatabaseDir "ManageFirewall.ps1") -Force
}

$desktopPath = [Environment]::GetFolderPath("Desktop")
$startMenuProgramsPath = [Environment]::GetFolderPath("Programs")
$startMenuFolder = Join-Path $startMenuProgramsPath "Navlight"
Ensure-Directory -Path $startMenuFolder

Install-Shortcut -ShortcutPath (Join-Path $desktopPath "Navlight Registration.lnk") -TargetPath (Join-Path $targetAppDir "Navlight.Registration.App.exe") -WorkingDirectory $targetAppDir
Install-Shortcut -ShortcutPath (Join-Path $startMenuFolder "Navlight Registration.lnk") -TargetPath (Join-Path $targetAppDir "Navlight.Registration.App.exe") -WorkingDirectory $targetAppDir

if ($InstallMode -in @("HostAndClient", "SingleUser")) {
    $powerShellExe = Join-Path $PSHOME "powershell.exe"
    $startMySqlScript = Join-Path $targetDatabaseDir "start-mysql.ps1"
    $stopMySqlScript = Join-Path $targetDatabaseDir "stop-mysql.ps1"
    $startArgs = "-ExecutionPolicy Bypass -File `"$startMySqlScript`" -Port $DatabasePort"
    $stopArgs = "-ExecutionPolicy Bypass -File `"$stopMySqlScript`" -Port $DatabasePort"

    Install-Shortcut -ShortcutPath (Join-Path $desktopPath "Navlight Start MySQL.lnk") -TargetPath $powerShellExe -WorkingDirectory $targetDatabaseDir -Arguments $startArgs
    Install-Shortcut -ShortcutPath (Join-Path $desktopPath "Navlight Stop MySQL.lnk") -TargetPath $powerShellExe -WorkingDirectory $targetDatabaseDir -Arguments $stopArgs
    Install-Shortcut -ShortcutPath (Join-Path $startMenuFolder "Navlight Start MySQL.lnk") -TargetPath $powerShellExe -WorkingDirectory $targetDatabaseDir -Arguments $startArgs
    Install-Shortcut -ShortcutPath (Join-Path $startMenuFolder "Navlight Stop MySQL.lnk") -TargetPath $powerShellExe -WorkingDirectory $targetDatabaseDir -Arguments $stopArgs
}

$powerShellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
$firewallScript = Join-Path $targetDatabaseDir "ManageFirewall.ps1"
$firewallArgs = "-NoProfile -NoExit -ExecutionPolicy Bypass -File `"$firewallScript`""
Install-Shortcut -ShortcutPath (Join-Path $desktopPath "Manage Firewall.lnk") -TargetPath $powerShellExe -WorkingDirectory $targetDatabaseDir -Arguments $firewallArgs -RunAsAdministrator
Install-Shortcut -ShortcutPath (Join-Path $startMenuFolder "Manage Firewall.lnk") -TargetPath $powerShellExe -WorkingDirectory $targetDatabaseDir -Arguments $firewallArgs -RunAsAdministrator

if (-not ("NavlightInstaller.ShellNotifications" -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace NavlightInstaller {
    public static class ShellNotifications {
        [DllImport("shell32.dll")]
        public static extern void SHChangeNotify(uint eventId, uint flags, IntPtr item1, IntPtr item2);
    }
}
'@
}
$associationsChanged = 0x08000000
$flush = 0x00001000
[NavlightInstaller.ShellNotifications]::SHChangeNotify($associationsChanged, $flush, [IntPtr]::Zero, [IntPtr]::Zero)

Write-Host "Navlight installation complete."
Write-Host "Mode: $InstallMode"
Write-Host "Install root: $InstallRoot"
Write-Host "Database server for the client: $resolvedDatabaseServer"