$hostScript = Join-Path (Split-Path -Parent $PSScriptRoot) "Navlight-Host\Database\StartMultiUserHostServer.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($hostScript, [ref]$null, [ref]$null)
foreach ($functionName in @("Test-ServerProcess", "Invoke-HostMySql", "Enable-SessionRemoteRoot")) {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
    }, $true)
    Invoke-Expression $definition.Extent.Text
}
$session = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.TryStatementAst] -and
        $node.Extent.Text -match "Starting the host MySQL server" -and
        $node.Extent.Text -match "DROP USER 'root'@'%'"
}, $true)
$finallyBlock = $session.Finally.Extent.Text
$finallyBody = $finallyBlock.Substring(1, $finallyBlock.Length - 2)

Describe "Temporary remote root account" {
    BeforeEach {
        $script:statements = @()
        Mock Invoke-HostMySql {
            param($Sql)
            $script:statements += $Sql
        }

    }

    It "creates a root account using the host password and full privileges" {
        $created = $false
        Enable-SessionRemoteRoot -Password "a'b\c" -AccountCreated ([ref]$created)
        $created | Should Be $true
        $script:statements.Count | Should Be 2
        $script:statements[0] | Should Match "NO_BACKSLASH_ESCAPES"
        $script:statements[0] | Should Match "CREATE USER 'root'@'%' IDENTIFIED BY 'a''b\\c'"
        $script:statements[0] | Should Not Match "ALTER USER|IF NOT EXISTS"
        $script:statements[1] | Should Match "GRANT ALL PRIVILEGES ON \*\.\* TO 'root'@'%' WITH GRANT OPTION"
    }

    It "does not claim an existing account when creation fails" {
        Mock Invoke-HostMySql { throw "Creation failed" }
        $created = $false
        { Enable-SessionRemoteRoot -Password "password" -AccountCreated ([ref]$created) } | Should Throw "Creation failed"
        $created | Should Be $false
        Assert-MockCalled Invoke-HostMySql -Times 1 -Exactly -Scope It
    }

    It "records the new account before granting privileges so it can be cleaned up on failure" {
        Mock Invoke-HostMySql {
            param($Sql)
            if ($Sql -match "^GRANT") { throw "Grant failed" }
        }
        $created = $false
        { Enable-SessionRemoteRoot -Password "password" -AccountCreated ([ref]$created) } | Should Throw "Grant failed"
        $created | Should Be $true
    }

    It "removes the firewall rule before dropping only the account it created" {
        $script:actions = @()
        Mock Remove-NetFirewallRule { $script:actions += "firewall" }
        Mock Get-NetTCPConnection { [pscustomobject]@{ OwningProcess = 42 } }
        Mock Test-ServerProcess { $true }
        Mock Invoke-HostMySql {
            param($Sql)
            if ($Sql -eq "DROP USER 'root'@'%';") { $script:actions += "account" }
        }
        $ruleCreated = $true
        $ruleName = "test-rule"
        $remoteRootCreated = $true
        $serverProcess = $null
        $port = 3306
        $settings = [pscustomobject]@{ Database = [pscustomobject]@{ Password = "password" } }
        $restoreServer = $false
        $restoreNetworkProfile = $null
        $previousMysqlPassword = $env:MYSQL_PWD
        $previousOutputEncoding = $OutputEncoding
        $sessionReady = $false
        $sessionError = $null

        Invoke-Expression $finallyBody
        ($script:actions -join ",") | Should Be "firewall,account"
        $remoteRootCreated | Should Be $false
    }

    It "does not remove an account from a different server" {
        Mock Get-NetTCPConnection { [pscustomobject]@{ OwningProcess = 99 } }
        Mock Test-ServerProcess { $false }
        $ruleCreated = $false
        $remoteRootCreated = $true
        $serverProcess = $null
        $port = 3306
        $restoreServer = $false
        $restoreNetworkProfile = $null
        $previousMysqlPassword = $env:MYSQL_PWD
        $previousOutputEncoding = $OutputEncoding
        $sessionReady = $false
        $sessionError = $null

        { Invoke-Expression $finallyBody } | Should Throw "Inspect the temporary"
        Assert-MockCalled Invoke-HostMySql -Times 0 -Exactly -Scope It
    }
}

Describe "MySQL error reporting" {
    It "redacts the root password from client errors" {
        $script:mysqlPath = Join-Path $TestDrive "mysql-error.exe"
        $script:port = 3306
        Add-Type -OutputAssembly $script:mysqlPath -OutputType ConsoleApplication -TypeDefinition @'
using System;
class Program {
    static int Main() {
        Console.Error.WriteLine("SQL failed near a'b and a''b");
        return 1;
    }
}
'@
        $previousPassword = $env:MYSQL_PWD
        try {
            $env:MYSQL_PWD = "a'b"
            try {
                Invoke-HostMySql -Sql "test" -FailureMessage "MySQL test failed"
                throw "Expected a MySQL error."
            }
            catch {
                $_.Exception.Message | Should Match "MySQL test failed"
                $_.Exception.Message | Should Match "\[redacted\]"
                $_.Exception.Message | Should Not Match "a'b|a''b"
            }
        }
        finally {
            $env:MYSQL_PWD = $previousPassword
        }
    }
}
