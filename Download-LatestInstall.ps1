[CmdletBinding()]
param(
    [string]$OutputDirectory = (Get-Location).Path
)

$ErrorActionPreference = "Stop"
$releaseUri = "https://api.github.com/repos/rogainizer/navlight-registration/releases/latest"
$headers = @{
    "User-Agent" = "Navlight-Release-Downloader"
    "Accept" = "application/vnd.github+json"
}

$previousSecurityProtocol = [Net.ServicePointManager]::SecurityProtocol
try {
    [Net.ServicePointManager]::SecurityProtocol = $previousSecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Write-Host "Checking the latest Navlight release on GitHub..."
    $release = Invoke-RestMethod -Uri $releaseUri -Headers $headers -ErrorAction Stop
    $assets = @($release.assets | Where-Object {
        $_.state -eq "uploaded" -and $_.name -match '^navreg-installer-[^<>:"/\\|?*]+-win-x64\.exe$'
    })
    if ($assets.Count -ne 1) {
        throw "The latest release '$($release.tag_name)' must contain exactly one Windows x64 Navlight installer EXE; found $($assets.Count)."
    }

    $asset = $assets[0]
    if ([string]::IsNullOrWhiteSpace($asset.browser_download_url) -or [long]$asset.size -le 0) {
        throw "The latest release asset is missing its download URL or size."
    }
    if (-not [string]::IsNullOrWhiteSpace($asset.digest) -and $asset.digest -notmatch '^sha256:[0-9a-fA-F]{64}$') {
        throw "The latest release asset has an unsupported checksum: $($asset.digest)"
    }

    if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    }
    $destination = Join-Path $OutputDirectory $asset.name
    if (Test-Path -LiteralPath $destination) {
        throw "The destination already exists: $destination. Remove it or choose another output directory."
    }

    $temporaryPath = Join-Path $OutputDirectory (".navlight-download-" + [Guid]::NewGuid().ToString("N") + ".tmp")
    try {
        Write-Host "Downloading $($asset.name) from release $($release.tag_name)..."
        $ProgressPreference = "SilentlyContinue"
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $temporaryPath -UseBasicParsing -ErrorAction Stop
        $downloadedFile = Get-Item -LiteralPath $temporaryPath
        if ($downloadedFile.Length -ne [long]$asset.size) {
            throw "Downloaded file size does not match the GitHub release asset."
        }
        if (-not [string]::IsNullOrWhiteSpace($asset.digest)) {
            $expectedHash = $asset.digest.Substring(7)
            $actualHash = (Get-FileHash -LiteralPath $temporaryPath -Algorithm SHA256).Hash
            if ($actualHash -ne $expectedHash) {
                throw "Downloaded file checksum does not match the GitHub release asset."
            }
        }
        Move-Item -LiteralPath $temporaryPath -Destination $destination -ErrorAction Stop
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath) {
            Remove-Item -LiteralPath $temporaryPath -Force
        }
    }

    Write-Host "Downloaded: $destination"
    Write-Host "Run the downloaded EXE to install Navlight."
}
finally {
    [Net.ServicePointManager]::SecurityProtocol = $previousSecurityProtocol
}
