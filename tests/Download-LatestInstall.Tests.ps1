$downloader = Join-Path (Split-Path -Parent $PSScriptRoot) "Download-LatestInstall.ps1"

Describe "Download-LatestInstall" {
    BeforeEach {
        $script:sourceFile = Join-Path $TestDrive "source.bin"
        [IO.File]::WriteAllText($script:sourceFile, "test release contents")
        $script:asset = [pscustomobject]@{
            name = "navreg-installer-v1-win-x64.exe"
            state = "uploaded"
            size = (Get-Item -LiteralPath $script:sourceFile).Length
            digest = "sha256:" + (Get-FileHash -LiteralPath $script:sourceFile -Algorithm SHA256).Hash
            browser_download_url = "https://github.com/example/installer.exe"
        }
        $script:zipAsset = [pscustomobject]@{
            name = "navlight-registration-v1-win-x64.zip"
            state = "uploaded"
            browser_download_url = "https://github.com/example/release.zip"
        }
        $script:release = [pscustomobject]@{ tag_name = "v1"; assets = @($script:zipAsset, $script:asset) }
        $script:outputDirectory = Join-Path $TestDrive ([Guid]::NewGuid().ToString("N"))
        $global:NavlightDownloadTestRelease = $script:release
        $global:NavlightDownloadTestSource = $script:sourceFile
        Mock Invoke-RestMethod { $global:NavlightDownloadTestRelease }
        Mock Invoke-WebRequest {
            param($Uri, $OutFile)
            Copy-Item -LiteralPath $global:NavlightDownloadTestSource -Destination $OutFile
        }
    }
    AfterEach {
        Remove-Variable -Name NavlightDownloadTestRelease, NavlightDownloadTestSource -Scope Global -ErrorAction SilentlyContinue
    }

    It "downloads and verifies the installer EXE rather than the ZIP" {
        & $downloader -OutputDirectory $script:outputDirectory

        $destination = Join-Path $script:outputDirectory $script:asset.name
        (Get-FileHash -LiteralPath $destination).Hash | Should Be (Get-FileHash -LiteralPath $script:sourceFile).Hash
        Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
            $Uri -eq "https://github.com/example/installer.exe"
        }
    }

    It "downloads to the current working folder by default" {
        New-Item -ItemType Directory -Path $script:outputDirectory | Out-Null
        Push-Location $script:outputDirectory
        try {
            & $downloader
            Test-Path -LiteralPath (Join-Path $script:outputDirectory $script:asset.name) | Should Be $true
        }
        finally {
            Pop-Location
        }
    }

    It "does not overwrite an existing download" {
        New-Item -ItemType Directory -Path $script:outputDirectory | Out-Null
        $destination = Join-Path $script:outputDirectory $script:asset.name
        Set-Content -LiteralPath $destination -Value "existing"

        { & $downloader -OutputDirectory $script:outputDirectory } | Should Throw
        (Get-Content -LiteralPath $destination) | Should Be "existing"
        Assert-MockCalled Invoke-WebRequest -Times 0 -Exactly -Scope It
    }

    It "removes a download with an incorrect checksum" {
        $script:asset.digest = "sha256:" + ("0" * 64)

        { & $downloader -OutputDirectory $script:outputDirectory } | Should Throw
        @(Get-ChildItem -LiteralPath $script:outputDirectory -Force).Count | Should Be 0
    }

    It "removes a partial download when the request fails" {
        Mock Invoke-WebRequest {
            param($Uri, $OutFile)
            Set-Content -LiteralPath $OutFile -Value "partial"
            throw "Simulated download failure"
        }

        { & $downloader -OutputDirectory $script:outputDirectory } | Should Throw
        @(Get-ChildItem -LiteralPath $script:outputDirectory -Force).Count | Should Be 0
    }

    It "rejects a release that has a ZIP but no matching installer EXE" {
        $script:release.assets = @($script:zipAsset)

        { & $downloader -OutputDirectory $script:outputDirectory } | Should Throw
        Assert-MockCalled Invoke-WebRequest -Times 0 -Exactly -Scope It
    }
}
