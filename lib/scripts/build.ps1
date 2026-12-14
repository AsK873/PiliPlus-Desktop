param(
    [string]$Arg = '',
    [ValidateSet('Local', 'Official')]
    [string]$BuildMode = '',
    [string]$Tag = '',
    [string]$SourceRoot = ''
)

$ErrorActionPreference = 'Stop'

try {
    . (Join-Path $PSScriptRoot 'build-common.ps1')

    $cwd = (Get-Location).Path
    $repoRoot = if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
        $cwd
    } else {
        (Resolve-Path -LiteralPath $SourceRoot).Path
    }
    if ($repoRoot -ne $cwd) {
        throw "build.ps1 must run from the repository root being built. Current='$cwd' SourceRoot='$repoRoot'"
    }
    $pubspecPath = Join-Path $repoRoot 'pubspec.yaml'
    $version = Get-PubspecVersionInfo -PubspecPath $pubspecPath

    $releaseTag = $Tag
    if ([string]::IsNullOrWhiteSpace($releaseTag) -and
        -not [string]::IsNullOrWhiteSpace($env:PILI_TAG)) {
        $releaseTag = $env:PILI_TAG
    }
    $mode = $BuildMode
    if ([string]::IsNullOrWhiteSpace($mode) -and
        -not [string]::IsNullOrWhiteSpace($env:PILI_BUILD_MODE)) {
        $mode = $env:PILI_BUILD_MODE
    }
    if ([string]::IsNullOrWhiteSpace($mode)) {
        $mode = if ([string]::IsNullOrWhiteSpace($releaseTag)) { 'Local' } else { 'Official' }
    }

    $metadata = New-BuildMetadata `
        -BuildMode $mode `
        -VersionName $version.ProductVersion `
        -Tag $releaseTag `
        -SourceRoot $repoRoot `
        -BuildDir $repoRoot
    $metadataPath = Join-Path $repoRoot 'pili_release.json'
    Write-BuildMetadataFile -Metadata $metadata -Path $metadataPath

    # GitHub Actions needs version/build number exported; local runs must not assume this file exists.
    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_ENV)) {
        Add-Content -Path $env:GITHUB_ENV -Value "version=$($metadata.versionName)"
        Add-Content -Path $env:GITHUB_ENV -Value "build_code=$($metadata.versionCode)"
        Add-Content -Path $env:GITHUB_ENV -Value "build_mode=$($metadata.mode)"
        Add-Content -Path $env:GITHUB_ENV -Value "pili_tag=$($metadata.releaseTag)"
        Add-Content -Path $env:GITHUB_ENV -Value "pili_dirty=$($metadata.dirty)"
    }

    Write-Host "BUILD METADATA: mode=$($metadata.mode) version=$($metadata.versionName) code=$($metadata.versionCode) tag='$($metadata.releaseTag)' commit=$($metadata.commitHash) dirty=$($metadata.dirty)"
    Write-Host "Wrote $metadataPath"
    exit 0
}
catch {
    Write-Error "Prebuild Error: $($_.Exception.Message)"
    exit 1
}
