$installer = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$null, [ref]$null)
$shortcutFunction = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Install-Shortcut"
}, $true).Extent.Text
$firewallShortcutCommands = @($ast.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.CommandAst] -and
        $node.GetCommandName() -eq "Install-Shortcut" -and
        $node.Extent.Text -match 'Manage Firewall\.lnk'
}, $true))
Invoke-Expression $shortcutFunction

Describe "Manage Firewall shortcut" {
    BeforeEach {
        $testRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString("N"))
        $desktopPath = Join-Path $testRoot "Desktop With Spaces"
        $startMenuFolder = Join-Path $testRoot "Start Menu"
        $targetDatabaseDir = Join-Path $testRoot "Navlight Install\Database"
        New-Item -ItemType Directory -Path $desktopPath, $startMenuFolder, $targetDatabaseDir -Force | Out-Null
    }

    It "creates elevated shortcuts in every install mode using the installed script" {
        $firewallShortcutCommands.Count | Should Be 2
        $powerShellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
        $firewallScript = Join-Path $targetDatabaseDir "ManageFirewall.ps1"
        $firewallArgs = "-NoProfile -NoExit -ExecutionPolicy Bypass -File `"$firewallScript`""

        foreach ($command in $firewallShortcutCommands) {
            $parent = $command.Parent
            while ($null -ne $parent) {
                ($parent -is [System.Management.Automation.Language.IfStatementAst]) | Should Be $false
                $parent = $parent.Parent
            }
            Invoke-Expression $command.Extent.Text
        }

        foreach ($folder in @($desktopPath, $startMenuFolder)) {
            $path = Join-Path $folder "Manage Firewall.lnk"
            Test-Path -LiteralPath $path | Should Be $true
            $bytes = [IO.File]::ReadAllBytes($path)
            ([BitConverter]::ToUInt32($bytes, 20) -band 0x2000) | Should Be 0x2000
            $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($path)
            $shortcut.TargetPath | Should Be (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe")
            $shortcut.WorkingDirectory | Should Be $targetDatabaseDir
            $shortcut.Arguments | Should Be "-NoProfile -NoExit -ExecutionPolicy Bypass -File `"$(Join-Path $targetDatabaseDir 'ManageFirewall.ps1')`""
        }
    }

    It "does not elevate ordinary shortcuts" {
        $path = Join-Path $desktopPath "ordinary.lnk"
        Install-Shortcut -ShortcutPath $path -TargetPath (Join-Path $env:SystemRoot "System32\notepad.exe") -WorkingDirectory $desktopPath
        ([BitConverter]::ToUInt32([IO.File]::ReadAllBytes($path), 20) -band 0x2000) | Should Be 0
    }
}
