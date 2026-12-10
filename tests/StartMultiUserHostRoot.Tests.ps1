$hostScript = Join-Path (Split-Path -Parent $PSScriptRoot) "Navlight-Host\Database\ManageFirewall.ps1"
$scriptText = Get-Content -LiteralPath $hostScript -Raw
$ast = [System.Management.Automation.Language.Parser]::ParseFile($hostScript, [ref]$null, [ref]$null)
$sessionFunction = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Test-HostAppSession"
}, $true)
Invoke-Expression $sessionFunction.Extent.Text

Describe "Host firewall session" {
    It "does not start or stop MySQL or modify database accounts" {
        $commands = @($ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst]
        }, $true) | ForEach-Object { $_.GetCommandName() })
        ($commands -contains "Start-Process") | Should Be $false
        ($commands -contains "mysql.exe") | Should Be $false
        ($commands -contains "mysqladmin.exe") | Should Be $false
        $scriptText | Should Not Match "(?i)\b(CREATE USER|DROP USER|GRANT ALL PRIVILEGES)\b"
    }

    It "keeps the firewall open only while the app process remains in Host mode" {
        $settingsPath = Join-Path $TestDrive "appsettings.json"
        $settings = @{
            InstallationMode = "HostAndClient"
            Database = @{ Server = [Environment]::MachineName }
        }
        $settings | ConvertTo-Json | Set-Content -LiteralPath $settingsPath
        Mock Get-Process { [pscustomobject]@{ Id = 42 } }

        Test-HostAppSession -ProcessId 42 -ConfigurationPath $settingsPath | Should Be $true

        $settings["InstallationMode"] = "ClientOnly"
        $settings | ConvertTo-Json | Set-Content -LiteralPath $settingsPath
        Test-HostAppSession -ProcessId 42 -ConfigurationPath $settingsPath | Should Be $false

    }

    It "removes the temporary firewall rule in the session finally block" {
        $finallyBlock = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.TryStatementAst] -and
                $node.Finally -and $node.Finally.Extent.Text -match "Remove-NetFirewallRule"
        }, $true)

        $finallyBlock | Should Not Be $null
    }
}
