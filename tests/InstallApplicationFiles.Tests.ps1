$installer = Join-Path (Split-Path -Parent $PSScriptRoot) "install-navlight.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$null, [ref]$null)
foreach ($functionName in @("Ensure-Directory", "Install-ApplicationFiles")) {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
    }, $true)
    Invoke-Expression $definition.Extent.Text
}

Describe "Installing application files" {
    BeforeEach {
        $installRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString("N"))
        $source = Join-Path $installRoot "payload"
        $target = Join-Path $installRoot "Navlight.Registration.App"
        New-Item -ItemType Directory -Path $source -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $source "Entries.xlsx"), "bundled sample")
        [IO.File]::WriteAllText((Join-Path $source "app.txt"), "new app")
    }

    It "installs the bundled workbook for a new installation" {
        Install-ApplicationFiles -SourceAppDir $source -TargetAppDir $target -InstallRoot $installRoot
        [IO.File]::ReadAllText((Join-Path $target "Entries.xlsx")) | Should Be "bundled sample"
    }

    It "preserves an existing workbook while replacing the application" {
        New-Item -ItemType Directory -Path $target | Out-Null
        [IO.File]::WriteAllText((Join-Path $target "Entries.xlsx"), "user edits")
        [IO.File]::WriteAllText((Join-Path $target "old.txt"), "old app")
        Install-ApplicationFiles -SourceAppDir $source -TargetAppDir $target -InstallRoot $installRoot
        [IO.File]::ReadAllText((Join-Path $target "Entries.xlsx")) | Should Be "user edits"
        [IO.File]::ReadAllText((Join-Path $target "app.txt")) | Should Be "new app"
        Test-Path -LiteralPath (Join-Path $target "old.txt") | Should Be $false
        @(Get-ChildItem -LiteralPath $installRoot -Filter ".navlight-entries-*.bak" -Force).Count | Should Be 0
    }

    It "restores the workbook when copying the new application fails" {
        New-Item -ItemType Directory -Path $target | Out-Null
        [IO.File]::WriteAllText((Join-Path $target "Entries.xlsx"), "user edits")
        { Install-ApplicationFiles -SourceAppDir (Join-Path $installRoot "missing") -TargetAppDir $target -InstallRoot $installRoot } | Should Throw
        [IO.File]::ReadAllText((Join-Path $target "Entries.xlsx")) | Should Be "user edits"
        @(Get-ChildItem -LiteralPath $installRoot -Filter ".navlight-entries-*.bak" -Force).Count | Should Be 0
    }

    It "retains the backup and reports its location if restoration fails" {
        New-Item -ItemType Directory -Path $target | Out-Null
        [IO.File]::WriteAllText((Join-Path $target "Entries.xlsx"), "user edits")
        Mock Ensure-Directory { throw "Simulated restore failure" }
        { Install-ApplicationFiles -SourceAppDir $source -TargetAppDir $target -InstallRoot $installRoot } | Should Throw "backup remains"
        $backups = @(Get-ChildItem -LiteralPath $installRoot -Filter ".navlight-entries-*.bak" -Force)
        $backups.Count | Should Be 1
        [IO.File]::ReadAllText($backups[0].FullName) | Should Be "user edits"
    }

    It "reports both failures and keeps the backup if copying and restoration fail" {
        New-Item -ItemType Directory -Path $target | Out-Null
        [IO.File]::WriteAllText((Join-Path $target "Entries.xlsx"), "user edits")
        Mock Ensure-Directory { throw "Simulated restore failure" }
        $message = ""
        try {
            Install-ApplicationFiles -SourceAppDir (Join-Path $installRoot "missing") -TargetAppDir $target -InstallRoot $installRoot
        }
        catch {
            $message = $_.Exception.Message
        }
        $message | Should Match "Replacing application files failed:"
        $message | Should Match "missing"
        $message | Should Match "Simulated restore failure"
        $backups = @(Get-ChildItem -LiteralPath $installRoot -Filter ".navlight-entries-*.bak" -Force)
        $backups.Count | Should Be 1
        $message | Should Match ([regex]::Escape($backups[0].FullName))
        [IO.File]::ReadAllText($backups[0].FullName) | Should Be "user edits"
    }
}
