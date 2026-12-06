$hostScript = Join-Path (Split-Path -Parent $PSScriptRoot) "Navlight-Host\Database\StartMultiUserHostServer.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($hostScript, [ref]$null, [ref]$null)
foreach ($functionName in @("Select-HostNetworkProfile", "Enable-HostPrivateNetwork", "Restore-HostNetworkProfile")) {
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
        $node.Extent.Text -match "Restore-HostNetworkProfile"
}, $true).Extent.Text

Describe "Multi-user host network profile" {
    BeforeEach {
        $script:profiles = @(
            [pscustomobject]@{ Name = "LAN"; InterfaceAlias = "Ethernet"; InterfaceIndex = 3; InstanceID = "lan-id"; NetworkCategory = "Public" }
        )
        $script:addresses = @(
            [pscustomobject]@{ InterfaceIndex = 3; IPAddress = "192.168.1.110" }
        )
        Mock Get-NetConnectionProfile { $script:profiles }
        Mock Get-NetIPAddress { $script:addresses }
        Mock Set-NetConnectionProfile {
            param($InterfaceIndex, $NetworkCategory)
            ($script:profiles | Where-Object { $InterfaceIndex -contains $_.InterfaceIndex }).NetworkCategory = $NetworkCategory
        }
        Mock Read-Host { "YES" }
    }

    It "selects the interface matching the configured host address" {
        $script:profiles += [pscustomobject]@{ Name = "WiFi"; InterfaceAlias = "WiFi"; InterfaceIndex = 5; InstanceID = "wifi-id"; NetworkCategory = "Public" }
        $script:addresses += [pscustomobject]@{ InterfaceIndex = 5; IPAddress = "192.168.86.98" }
        $selected = Select-HostNetworkProfile -Server "192.168.1.110"
        $selected.InterfaceIndex | Should Be 3
        Assert-MockCalled Read-Host -Times 0 -Exactly -Scope It
    }

    It "asks the user when multiple interfaces do not match" {
        $script:profiles += [pscustomobject]@{ Name = "WiFi"; InterfaceAlias = "WiFi"; InterfaceIndex = 5; InstanceID = "wifi-id"; NetworkCategory = "Public" }
        Mock Read-Host { "2" }
        $selected = Select-HostNetworkProfile -Server "192.168.1.111"
        $selected.InterfaceIndex | Should Be 5
    }

    It "requires confirmation before changing a Public network" {
        Mock Read-Host { "no" }
        $restore = $null
        { Enable-HostPrivateNetwork -Profile $script:profiles[0] -RestoreProfile ([ref]$restore) } | Should Throw "not confirmed"
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
        $restore | Should BeNullOrEmpty
    }

    It "temporarily changes and restores the selected network" {
        $restore = $null
        Enable-HostPrivateNetwork -Profile $script:profiles[0] -RestoreProfile ([ref]$restore)
        $script:profiles[0].NetworkCategory | Should Be "Private"
        $restore.InstanceID | Should Be "lan-id"
        Restore-HostNetworkProfile -OriginalProfile $restore
        $script:profiles[0].NetworkCategory | Should Be "Public"
        Assert-MockCalled Set-NetConnectionProfile -Times 2 -Exactly -Scope It
    }

    It "does not change or restore an already Private profile" {
        $script:profiles[0].NetworkCategory = "Private"
        $restore = $null
        Enable-HostPrivateNetwork -Profile $script:profiles[0] -RestoreProfile ([ref]$restore)
        $restore | Should BeNullOrEmpty
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
        Assert-MockCalled Read-Host -Times 0 -Exactly -Scope It
    }

    It "rejects domain-controlled networks" {
        $script:profiles[0].NetworkCategory = "DomainAuthenticated"
        $restore = $null
        { Enable-HostPrivateNetwork -Profile $script:profiles[0] -RestoreProfile ([ref]$restore) } | Should Throw "domain or network policy"
        Assert-MockCalled Set-NetConnectionProfile -Times 0 -Exactly -Scope It
    }

    It "does not overwrite a different network during cleanup" {
        $restore = $null
        Enable-HostPrivateNetwork -Profile $script:profiles[0] -RestoreProfile ([ref]$restore)
        $script:profiles[0].InstanceID = "different-id"
        { Restore-HostNetworkProfile -OriginalProfile $restore } | Should Throw "restore its Public profile manually"
        Assert-MockCalled Set-NetConnectionProfile -Times 1 -Exactly -Scope It
    }

    It "keeps enough state to restore if the profile change reports an error" {
        Mock Set-NetConnectionProfile {
            $script:profiles[0].NetworkCategory = "Private"
            throw "Simulated change failure"
        }
        $restore = $null
        { Enable-HostPrivateNetwork -Profile $script:profiles[0] -RestoreProfile ([ref]$restore) } | Should Throw "Simulated change failure"
        $restore.InstanceID | Should Be "lan-id"
        Mock Set-NetConnectionProfile { $script:profiles[0].NetworkCategory = "Public" }
        Restore-HostNetworkProfile -OriginalProfile $restore
        $script:profiles[0].NetworkCategory | Should Be "Public"
    }

    It "restores the original profile if database startup fails" {
        Mock Start-Process { throw "Simulated database startup failure" }
        $originalServer = "192.168.1.110"
        $port = 3306
        $mysqldPath = "C:\test\mysqld.exe"
        $databaseRoot = "C:\test"
        $mysqlRoot = "C:\test\mysql"
        $dataRoot = "C:\test\data"
        $serverProcess = $null
        $ruleCreated = $false
        $restoreServer = $false
        $restoreNetworkProfile = $null
        $previousMysqlPassword = $env:MYSQL_PWD
        $previousOutputEncoding = $OutputEncoding
        $sessionReady = $false
        $sessionError = $null

        { Invoke-Expression $sessionBlock } | Should Throw "Simulated database startup failure"
        $script:profiles[0].NetworkCategory | Should Be "Public"
        Assert-MockCalled Set-NetConnectionProfile -Times 2 -Exactly -Scope It
    }
}
