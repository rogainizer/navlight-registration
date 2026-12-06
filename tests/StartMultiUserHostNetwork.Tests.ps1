$hostScript = Join-Path (Split-Path -Parent $PSScriptRoot) "Navlight-Host\Database\StartMultiUserHostServer.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($hostScript, [ref]$null, [ref]$null)
foreach ($functionName in @("Select-HostNetworkProfile", "New-HostFirewallRule", "Test-ServerProcess", "Invoke-HostMySql", "Enable-SessionRemoteRoot")) {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
    }, $true)
    Invoke-Expression $definition.Extent.Text
}
$sessionBlock = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.TryStatementAst] -and
        $node.Extent.Text -match "Starting the host MySQL server" -and
        $node.Extent.Text -match "DROP USER 'root'@'%'"
}, $true).Extent.Text

Describe "Multi-user host network" {
    BeforeEach {
        $script:profiles = @(
            [pscustomobject]@{ Name = "LAN"; InterfaceAlias = "Ethernet"; InterfaceIndex = 3; NetworkCategory = "Public" }
        )
        $script:addresses = @(
            [pscustomobject]@{ InterfaceIndex = 3; IPAddress = "192.168.1.110" }
        )
        Mock Get-NetConnectionProfile { $script:profiles }
        Mock Get-NetIPAddress { $script:addresses }
        Mock Set-NetConnectionProfile { throw "The network profile must not be changed" }
        Mock Read-Host { "2" }
        Mock New-NetFirewallRule {}
    }

    It "selects the interface matching the configured host address" {
        $script:profiles += [pscustomobject]@{ Name = "WiFi"; InterfaceAlias = "WiFi"; InterfaceIndex = 5; NetworkCategory = "Public" }
        $script:addresses += [pscustomobject]@{ InterfaceIndex = 5; IPAddress = "192.168.86.98" }
        $selected = Select-HostNetworkProfile -Server "192.168.1.110"
        $selected.InterfaceIndex | Should Be 3
        Assert-MockCalled Read-Host -Times 0 -Exactly -Scope It
    }

    It "asks the user when multiple interfaces do not match" {
        $script:profiles += [pscustomobject]@{ Name = "WiFi"; InterfaceAlias = "WiFi"; InterfaceIndex = 5; NetworkCategory = "Public" }
        $selected = Select-HostNetworkProfile -Server "192.168.1.111"
        $selected.InterfaceIndex | Should Be 5
    }

    It "allows only the requested subnet, selected interface and MySQL executable on Public" {
        New-HostFirewallRule -Profile $script:profiles[0] -RuleName "test-rule" -MySqlPath "C:\test\mysqld.exe" -Port 3306

        Assert-MockCalled New-NetFirewallRule -Times 1 -Exactly -Scope It -ParameterFilter {
            $Name -eq "test-rule" -and $Profile -eq "Public" -and $Direction -eq "Inbound" -and
            $Action -eq "Allow" -and $Protocol -eq "TCP" -and $LocalPort -eq 3306 -and
            $RemoteAddress -eq "192.168.1.0/24" -and @($InterfaceAlias).Count -eq 1 -and
            $InterfaceAlias[0].IsMatch("Ethernet") -and -not $InterfaceAlias[0].IsMatch("WiFi") -and
            $Program -eq "C:\test\mysqld.exe"
        }
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
        $script:profiles[0].NetworkCategory | Should Be "Public"
    }

    It "uses the selected Private firewall profile without changing it" {
        $script:profiles[0].NetworkCategory = "Private"
        New-HostFirewallRule -Profile $script:profiles[0] -RuleName "test-rule" -MySqlPath "C:\test\mysqld.exe" -Port 3306
        Assert-MockCalled New-NetFirewallRule -Times 1 -Exactly -Scope It -ParameterFilter { $Profile -eq "Private" }
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
    }

    It "rejects a wildcard interface instead of broadening the firewall rule" {
        $script:profiles[0].InterfaceAlias = "Ethernet*"
        { New-HostFirewallRule -Profile $script:profiles[0] -RuleName "test-rule" -MySqlPath "C:\test\mysqld.exe" -Port 3306 } | Should Throw "cannot be used safely"
        Assert-MockCalled New-NetFirewallRule -Times 0 -Exactly -Scope It
    }

    It "opens and removes the scoped rule during a Public host session" {
        $process = [pscustomobject]@{ Id = 42; HasExited = $false }
        $process | Add-Member ScriptMethod Refresh {}
        $process | Add-Member ScriptMethod WaitForExit { param($timeout) return $true }
        Mock Start-Process { $process }
        Mock Start-Sleep {}
        Mock Get-NetTCPConnection { [pscustomobject]@{ LocalAddress = "0.0.0.0"; OwningProcess = 42 } }
        Mock Test-ServerProcess { $true }
        Mock Enable-SessionRemoteRoot { param($Password, $AccountCreated) $AccountCreated.Value = $true }
        Mock Invoke-HostMySql {}
        Mock Remove-NetFirewallRule {}
        Mock Get-Process {}
        Mock Read-Host { "" }
        function Invoke-TestMySqlAdmin { $global:LASTEXITCODE = 0 }

        $originalServer = "localhost"
        $port = 3306
        $mysqldPath = "C:\test\mysqld.exe"
        $mysqlAdminPath = "Invoke-TestMySqlAdmin"
        $databaseRoot = "C:\test"
        $mysqlRoot = "C:\test\mysql"
        $dataRoot = "C:\test\data"
        $settings = [pscustomobject]@{ Database = [pscustomobject]@{ Password = "password"; Database = "test" } }
        $serverProcess = $null
        $ruleName = "test-rule"
        $ruleCreated = $false
        $remoteRootCreated = $false
        $restoreServer = $false
        $previousMysqlPassword = $env:MYSQL_PWD
        $previousOutputEncoding = $OutputEncoding
        $sessionReady = $false
        $sessionError = $null

        Invoke-Expression $sessionBlock

        Assert-MockCalled New-NetFirewallRule -Times 1 -Exactly -Scope It -ParameterFilter {
            $Profile -eq "Public" -and $RemoteAddress -eq "192.168.1.0/24" -and
            @($InterfaceAlias).Count -eq 1 -and $InterfaceAlias[0].IsMatch("Ethernet") -and
            -not $InterfaceAlias[0].IsMatch("WiFi") -and $Program -eq "C:\test\mysqld.exe"
        }
        Assert-MockCalled Remove-NetFirewallRule -Times 1 -Exactly -Scope It -ParameterFilter { $Name -eq "test-rule" }
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
        $script:profiles[0].NetworkCategory | Should Be "Public"
    }

    It "leaves the profile unchanged if database startup fails" {
        Mock Start-Process { throw "Simulated database startup failure" }
        $originalServer = "192.168.1.110"
        $port = 3306
        $mysqldPath = "C:\test\mysqld.exe"
        $databaseRoot = "C:\test"
        $mysqlRoot = "C:\test\mysql"
        $dataRoot = "C:\test\data"
        $serverProcess = $null
        $ruleCreated = $false
        $remoteRootCreated = $false
        $restoreServer = $false
        $previousMysqlPassword = $env:MYSQL_PWD
        $previousOutputEncoding = $OutputEncoding
        $sessionReady = $false
        $sessionError = $null

        { Invoke-Expression $sessionBlock } | Should Throw "Simulated database startup failure"
        $script:profiles[0].NetworkCategory | Should Be "Public"
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
        Assert-MockCalled New-NetFirewallRule -Times 0 -Exactly -Scope It
    }
}
