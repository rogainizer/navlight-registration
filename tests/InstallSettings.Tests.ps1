$installer = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$null, [ref]$null)
$definition = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Write-AppSettings"
}, $true)
Invoke-Expression $definition.Extent.Text

Describe "Installer database settings" {
    It "records the installation mode alongside the database settings" {
        $settingsPath = Join-Path $TestDrive "appsettings.json"
        Write-AppSettings -Path $settingsPath -Server "192.168.1.110" -Port 3306 -Name "navlight" -User "root" -Password "test" -Mode "HostAndClient"
        $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
        $settings.InstallationMode | Should Be "HostAndClient"
        $settings.Database.Server | Should Be "192.168.1.110"
    }
}
