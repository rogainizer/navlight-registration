$guiScript = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight-gui.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($guiScript, [ref]$null, [ref]$null)
$updateUi = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Update-UiForMode"
}, $true).Extent.Text

Describe "Installer mode selection" {
    It "restores the network default after SingleUser and keeps a custom address between network modes" {
        $cmbMode = [pscustomobject]@{ SelectedItem = "SingleUser" }
        $txtDbHost = [pscustomobject]@{ Text = "192.168.1.110"; Enabled = $true }
        $grpHost = [pscustomobject]@{ Visible = $false }
        $grpMySql = [pscustomobject]@{ Visible = $false }
        $chkDownloadMySql = [pscustomobject]@{ Checked = $true }
        $lblMySqlZip = [pscustomobject]@{ Enabled = $false }
        $txtMySqlZip = [pscustomobject]@{ Enabled = $false }
        $btnBrowseMySqlZip = [pscustomobject]@{ Enabled = $false }
        Invoke-Expression $updateUi

        Update-UiForMode
        $txtDbHost.Text | Should Be "localhost"
        $txtDbHost.Enabled | Should Be $false

        $cmbMode.SelectedItem = "ClientOnly"
        Update-UiForMode
        $txtDbHost.Text | Should Be "192.168.1.110"
        $txtDbHost.Enabled | Should Be $true

        $cmbMode.SelectedItem = "SingleUser"
        Update-UiForMode
        $cmbMode.SelectedItem = "HostAndClient"
        Update-UiForMode
        $txtDbHost.Text | Should Be "192.168.1.110"
        $txtDbHost.Enabled | Should Be $true

        $txtDbHost.Text = "192.168.1.109"
        $cmbMode.SelectedItem = "ClientOnly"
        Update-UiForMode
        $txtDbHost.Text | Should Be "192.168.1.109"
    }
}
