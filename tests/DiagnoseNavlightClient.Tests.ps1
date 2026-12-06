$diagnostic = Join-Path (Split-Path -Parent $PSScriptRoot) "Diagnose-NavlightClient.ps1"

Describe "Navlight client diagnostic" {
    BeforeEach {
        $testRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Path $testRoot | Out-Null
        $settingsPath = Join-Path $testRoot "appsettings.json"
        $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        $port = $listener.LocalEndpoint.Port
        @{
            Database = @{
                Server = "127.0.0.1"
                Port = $port
                Database = "navlight-registration"
                User = "navlight"
                Password = "test-secret"
            }
        } | ConvertTo-Json | Set-Content -LiteralPath $settingsPath
    }

    AfterEach {
        $listener.Stop()
    }

    It "checks TCP but clearly reports when login cannot be tested" {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq "mysql.exe" }
        $output = @(& $diagnostic -SettingsPath $settingsPath -TimeoutSeconds 1)
        ($output -join "`n") | Should Match "TCP 127\.0\.0\.1:$port : reachable"
        ($output -join "`n") | Should Match "authentication was NOT tested"
        ($output -join "`n") | Should Match "points to the client itself"
        ($output -join "`n") | Should Not Match "test-secret"
    }

    It "reports an unreachable configured port" {
        $listener.Stop()
        { & $diagnostic -SettingsPath $settingsPath -TimeoutSeconds 1 } | Should Throw "could not reach the configured database port"
    }

    It "rejects invalid settings" {
        Set-Content -LiteralPath $settingsPath -Value '{"Database":{"Server":"localhost","Port":0}}'
        { & $diagnostic -SettingsPath $settingsPath } | Should Throw "valid port"
    }

    It "does not include a malformed settings file in the error" {
        Set-Content -LiteralPath $settingsPath -Value '{"Password":"test-secret", invalid}'
        try {
            & $diagnostic -SettingsPath $settingsPath
            throw "Expected an invalid settings error."
        }
        catch {
            $_.Exception.Message | Should Match "Could not read the client settings"
            $_.Exception.Message | Should Not Match "test-secret"
        }
    }

    It "tests login without passing or displaying the password and restores the environment" {
        $mysql = Join-Path $testRoot "mysql.exe"
        Add-Type -OutputAssembly $mysql -OutputType ConsoleApplication -TypeDefinition @'
using System;
class Program {
    static int Main(string[] args) {
        if (Environment.GetEnvironmentVariable("MYSQL_PWD") != "test-secret") return 2;
        if (Array.Exists(args, arg => arg.Contains("test-secret"))) return 3;
        if (!Array.Exists(args, arg => arg == "--database=navlight-registration")) return 4;
        if (!Array.Exists(args, arg => arg == "--ssl-mode=DISABLED")) return 5;
        Console.WriteLine("1");
        return 0;
    }
}
'@
        $oldPassword = [Environment]::GetEnvironmentVariable("MYSQL_PWD", "Process")
        try {
            [Environment]::SetEnvironmentVariable("MYSQL_PWD", "previous-value", "Process")
            $output = @(& $diagnostic -SettingsPath $settingsPath -MySqlClientPath $mysql -TimeoutSeconds 1)
            ($output -join "`n") | Should Match "Database authentication and access succeeded"
            ($output -join "`n") | Should Not Match "test-secret"
            [Environment]::GetEnvironmentVariable("MYSQL_PWD", "Process") | Should Be "previous-value"

            $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
            $settings.Database.Password = "incorrect"
            $settings | ConvertTo-Json | Set-Content -LiteralPath $settingsPath
            { & $diagnostic -SettingsPath $settingsPath -MySqlClientPath $mysql -TimeoutSeconds 1 } | Should Throw "MySQL login or database access failed"
            [Environment]::GetEnvironmentVariable("MYSQL_PWD", "Process") | Should Be "previous-value"
        }
        finally {
            [Environment]::SetEnvironmentVariable("MYSQL_PWD", $oldPassword, "Process")
        }
    }
}
