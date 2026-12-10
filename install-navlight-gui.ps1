[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.Text = "Navlight Installer"
$form.StartPosition = "CenterScreen"
$form.Size = New-Object System.Drawing.Size(720, 220)
$form.MinimumSize = New-Object System.Drawing.Size(720, 220)
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$form.MaximizeBox = $false

$y = 16

$lblInstallRoot = New-Object System.Windows.Forms.Label
$lblInstallRoot.Text = "Install folder"
$lblInstallRoot.Location = New-Object System.Drawing.Point(16, $y)
$lblInstallRoot.AutoSize = $true
$form.Controls.Add($lblInstallRoot)

$txtInstallRoot = New-Object System.Windows.Forms.TextBox
$txtInstallRoot.Location = New-Object System.Drawing.Point(180, ($y - 3))
$txtInstallRoot.Size = New-Object System.Drawing.Size(440, 24)
$txtInstallRoot.Text = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "NavlightRegistration"
$form.Controls.Add($txtInstallRoot)

$btnBrowseInstall = New-Object System.Windows.Forms.Button
$btnBrowseInstall.Text = "Browse..."
$btnBrowseInstall.Location = New-Object System.Drawing.Point(628, ($y - 4))
$btnBrowseInstall.Size = New-Object System.Drawing.Size(72, 26)
$form.Controls.Add($btnBrowseInstall)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = ""
$lblStatus.Location = New-Object System.Drawing.Point(16, 130)
$lblStatus.Size = New-Object System.Drawing.Size(684, 20)
$form.Controls.Add($lblStatus)

$btnInstall = New-Object System.Windows.Forms.Button
$btnInstall.Text = "Install"
$btnInstall.Location = New-Object System.Drawing.Point(538, 160)
$btnInstall.Size = New-Object System.Drawing.Size(78, 28)
$form.Controls.Add($btnInstall)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = "Cancel"
$btnCancel.Location = New-Object System.Drawing.Point(622, 160)
$btnCancel.Size = New-Object System.Drawing.Size(78, 28)
$form.Controls.Add($btnCancel)

$folderDialog = New-Object System.Windows.Forms.FolderBrowserDialog

$btnBrowseInstall.add_Click({
    $folderDialog.SelectedPath = $txtInstallRoot.Text
    if ($folderDialog.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $txtInstallRoot.Text = $folderDialog.SelectedPath
    }
})

$btnCancel.add_Click({
    $form.Close()
})

$btnInstall.add_Click({
    $installRoot = $txtInstallRoot.Text.Trim()

    if ([string]::IsNullOrWhiteSpace($installRoot)) {
        [System.Windows.Forms.MessageBox]::Show($form, "Please choose an install folder.", "Validation", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
        return
    }

    $installScriptPath = Join-Path $PSScriptRoot "install-navlight.ps1"
    if (-not (Test-Path -LiteralPath $installScriptPath)) {
        [System.Windows.Forms.MessageBox]::Show($form, "install-navlight.ps1 was not found in this folder.", "Installer Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        return
    }

    $targetAppDir = Join-Path $installRoot "Navlight.Registration.App"
    $targetDatabaseDir = Join-Path $installRoot "Database"
    $overwriteConfirmed = $false
    if ((Test-Path -LiteralPath $targetAppDir -PathType Container) -or
        (Test-Path -LiteralPath $targetDatabaseDir -PathType Container)) {
        $confirmResult = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "An existing Navlight installation was found in '$installRoot'." + [Environment]::NewLine + [Environment]::NewLine +
            "Continuing permanently deletes its application files, database, and saved event data before installing the new version. This cannot be undone. Continue?",
            "Existing Installation Found",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning,
            [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($confirmResult -ne [System.Windows.Forms.DialogResult]::Yes) {
            return
        }
        $overwriteConfirmed = $true
    }

    $arguments = @{
        InstallMode                 = "SingleUser"
        InstallRoot                 = $installRoot
        DatabaseServer              = "localhost"
        DatabasePort                = 3306
        DatabaseName                = "navlight-registration"
        DatabaseUser                = "root"
        DatabasePassword            = (ConvertTo-SecureString "root" -AsPlainText -Force)
        NonInteractive              = $true
        DownloadMySqlAutomatically  = $true
        OverwriteConfirmed          = $overwriteConfirmed
    }

    $btnInstall.Enabled = $false
    $btnCancel.Enabled = $false
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    $lblStatus.Text = "Installing, please wait..."
    [System.Windows.Forms.Application]::DoEvents()

    try {
        & $installScriptPath @arguments
        [System.Windows.Forms.MessageBox]::Show($form, "Navlight installation completed successfully.", "Install Complete", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        $form.Close()
    }
    catch {
        $message = if ($_.Exception) { $_.Exception.Message } else { "$($_)" }
        [System.Windows.Forms.MessageBox]::Show($form, $message, "Install Failed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        $lblStatus.Text = "Install failed."
    }
    finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        $btnInstall.Enabled = $true
        $btnCancel.Enabled = $true
        if ($lblStatus.Text -eq "Installing, please wait...") {
            $lblStatus.Text = ""
        }
    }
})

[void]$form.ShowDialog()
