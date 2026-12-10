$installer = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$null, [ref]$null)
$removeFunction = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Remove-ExistingInstallation"
}, $true).Extent.Text
Invoke-Expression $removeFunction

Describe "Removing an existing installation" {
    It "removes app and database files while leaving unrelated files in the install folder" {
        $installRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString("N"))
        $appDir = Join-Path $installRoot "Navlight.Registration.App"
        $databaseDir = Join-Path $installRoot "Database"
        New-Item -ItemType Directory -Path $appDir, $databaseDir -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $appDir "Entries.xlsx"), "user data")
        [IO.File]::WriteAllText((Join-Path $databaseDir "database.dat"), "database data")
        [IO.File]::WriteAllText((Join-Path $installRoot "other.txt"), "unrelated")

        Remove-ExistingInstallation -InstallRoot $installRoot -DatabasePort 3306

        Test-Path -LiteralPath $appDir | Should Be $false
        Test-Path -LiteralPath $databaseDir | Should Be $false
        [IO.File]::ReadAllText((Join-Path $installRoot "other.txt")) | Should Be "unrelated"
    }
}
