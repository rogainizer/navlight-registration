$installer = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$null, [ref]$null)
$shortcutFunction = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Install-Shortcut"
}, $true).Extent.Text
$hostShortcutBlock = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.IfStatementAst] -and
        $node.Extent.Text -match 'Navlight Start Multi-User Host\.lnk'
}, $true).Extent.Text
Invoke-Expression $shortcutFunction

Describe "Multi-user host shortcut" {
    BeforeEach {
        $testRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString("N"))
        $desktopPath = Join-Path $testRoot "Desktop With Spaces"
        $startMenuFolder = Join-Path $testRoot "Start Menu"
        $targetDatabaseDir = Join-Path $testRoot "Navlight Install\Database"
        New-Item -ItemType Directory -Path $desktopPath, $startMenuFolder, $targetDatabaseDir -Force | Out-Null
    }

    It "creates elevated shortcuts for HostAndClient using the installed script" {
        $InstallMode = "HostAndClient"
        Invoke-Expression $hostShortcutBlock

        foreach ($folder in @($desktopPath, $startMenuFolder)) {
            $path = Join-Path $folder "Navlight Start Multi-User Host.lnk"
            Test-Path -LiteralPath $path | Should Be $true
            $bytes = [IO.File]::ReadAllBytes($path)
            ([BitConverter]::ToUInt32($bytes, 20) -band 0x2000) | Should Be 0x2000
            $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($path)
            $shortcut.TargetPath | Should Be (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe")
            $shortcut.WorkingDirectory | Should Be $targetDatabaseDir
            $shortcut.Arguments | Should Be "-NoProfile -NoExit -ExecutionPolicy Bypass -File `"$(Join-Path $targetDatabaseDir 'StartMultiUserHostServer.ps1')`""
        }
    }

    It "does not create host shortcuts for other installation modes" {
        foreach ($InstallMode in @("ClientOnly", "SingleUser")) {
            Invoke-Expression $hostShortcutBlock
        }
        Test-Path -LiteralPath (Join-Path $desktopPath "Navlight Start Multi-User Host.lnk") | Should Be $false
        Test-Path -LiteralPath (Join-Path $startMenuFolder "Navlight Start Multi-User Host.lnk") | Should Be $false
    }

    It "does not elevate ordinary shortcuts" {
        $path = Join-Path $desktopPath "ordinary.lnk"
        Install-Shortcut -ShortcutPath $path -TargetPath (Join-Path $env:SystemRoot "System32\notepad.exe") -WorkingDirectory $desktopPath
        ([BitConverter]::ToUInt32([IO.File]::ReadAllBytes($path), 20) -band 0x2000) | Should Be 0
    }
}
