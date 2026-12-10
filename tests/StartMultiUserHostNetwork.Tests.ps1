$hostScript = Join-Path (Split-Path -Parent $PSScriptRoot) "Navlight-Host\Database\ManageFirewall.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($hostScript, [ref]$null, [ref]$null)
foreach ($functionName in @("Select-HostNetworkProfile", "New-HostFirewallRule")) {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
    }, $true)
    Invoke-Expression $definition.Extent.Text
}

Describe "Multi-user host network" {
    BeforeEach {
        $script:profiles = @(
            [pscustomobject]@{ Name = "LAN"; InterfaceAlias = "Ethernet"; InterfaceIndex = 3; NetworkCategory = "Public" }
        )
        $script:addresses = @(
            [pscustomobject]@{ InterfaceIndex = 3; IPAddress = "127.0.0.1" }
        )
        Mock Get-NetConnectionProfile { $script:profiles }
        Mock Get-NetIPAddress { $script:addresses }
        Mock Set-NetConnectionProfile { throw "The network profile must not be changed" }
        Mock Read-Host { "2" }
        $script:createdRule = $null
        Mock New-NetFirewallRule {
            $script:createdRule = @{
                Name = $Name
                Profile = $Profile
                Direction = $Direction
                Action = $Action
                Protocol = $Protocol
                LocalPort = $LocalPort
                RemoteAddress = $RemoteAddress
                InterfaceAlias = $InterfaceAlias
                Program = $Program
            }
        }
    }

    It "selects the interface matching the configured host address" {
        $script:profiles += [pscustomobject]@{ Name = "WiFi"; InterfaceAlias = "WiFi"; InterfaceIndex = 5; NetworkCategory = "Public" }
        $script:addresses += [pscustomobject]@{ InterfaceIndex = 5; IPAddress = "192.168.86.98" }
        $selected = Select-HostNetworkProfile -Server "localhost"
        $selected.InterfaceIndex | Should Be 3
        Assert-MockCalled Read-Host -Times 0 -Exactly -Scope It
    }

    It "asks the user when multiple interfaces do not match" {
        $script:profiles += [pscustomobject]@{ Name = "WiFi"; InterfaceAlias = "WiFi"; InterfaceIndex = 5; NetworkCategory = "Public" }
        $selected = Select-HostNetworkProfile -Server "unresolved-navlight-host.invalid"
        $selected.InterfaceIndex | Should Be 5
    }

    It "allows only the requested subnet, selected interface and MySQL executable on Public" {
        New-HostFirewallRule -Profile $script:profiles[0] -RuleName "test-rule" -MySqlPath "C:\test\mysqld.exe" -Port 3306

        $script:createdRule.Name | Should Be "test-rule"
        $script:createdRule.Profile | Should Be "Public"
        $script:createdRule.Direction | Should Be "Inbound"
        $script:createdRule.Action | Should Be "Allow"
        $script:createdRule.Protocol | Should Be "TCP"
        $script:createdRule.LocalPort | Should Be 3306
        $script:createdRule.RemoteAddress | Should Be "192.168.1.0/24"
        @($script:createdRule.InterfaceAlias).Count | Should Be 1
        $script:createdRule.InterfaceAlias[0].IsMatch("Ethernet") | Should Be $true
        $script:createdRule.InterfaceAlias[0].IsMatch("WiFi") | Should Be $false
        $script:createdRule.Program | Should Be "C:\test\mysqld.exe"
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
        $script:profiles[0].NetworkCategory | Should Be "Public"
    }

    It "uses the selected Private firewall profile without changing it" {
        $script:profiles[0].NetworkCategory = "Private"
        New-HostFirewallRule -Profile $script:profiles[0] -RuleName "test-rule" -MySqlPath "C:\test\mysqld.exe" -Port 3306
        $script:createdRule.Profile | Should Be "Private"
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
    }

    It "rejects a wildcard interface instead of broadening the firewall rule" {
        $script:profiles[0].InterfaceAlias = "Ethernet*"
        { New-HostFirewallRule -Profile $script:profiles[0] -RuleName "test-rule" -MySqlPath "C:\test\mysqld.exe" -Port 3306 } | Should Throw "cannot be used safely"
        $script:createdRule | Should Be $null
    }
}
