$guiScript = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight-gui.ps1"
$guiSource = Get-Content -LiteralPath $guiScript -Raw
$coreScript = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight.ps1"
$coreAst = [System.Management.Automation.Language.Parser]::ParseFile($coreScript, [ref]$null, [ref]$null)
$installModeParameter = $coreAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq "InstallMode" }
$nativeInstaller = Join-Path (Split-Path -Parent $PSScriptRoot) "Navlight-Installer\Navlight.Installer\Program.cs"
$nativeSource = Get-Content -LiteralPath $nativeInstaller -Raw

Describe "Single-user installer GUI" {
    It "shows only the install folder setting" {
        $guiSource | Should Match 'Text = "Install folder"'
        $guiSource | Should Not Match '\$cmbMode|\$txtDbHost|\$numDbPort|\$txtDbName|\$txtDbUser|\$chkDownloadMySql|\$txtMySqlZip|\$txtDbPassword|Database password'
        $guiSource | Should Match 'DatabasePassword\s+=\s+\(ConvertTo-SecureString "root"'
        $nativeSource | Should Not Match '_databasePasswordText|Database password'
        $nativeSource | Should Match 'DatabasePassword = "root"'
    }

    It "always configures SingleUser and confirms before overwriting an installation" {
        $guiSource | Should Match 'InstallMode\s+=\s+"SingleUser"'
        $guiSource | Should Match 'OverwriteConfirmed\s+=\s+\$overwriteConfirmed'
        $guiSource | Should Match 'DialogResult\]::Yes'
        $guiSource | Should Match 'permanently deletes its application files, database, and saved event data'
    }

    It "defaults the command-line installer to SingleUser without prompting for a mode" {
        $installModeParameter.DefaultValue.Extent.Text | Should Be '"SingleUser"'
        $coreSource = Get-Content -LiteralPath $coreScript -Raw
        $coreSource | Should Not Match 'Choose installation mode'
    }
}
