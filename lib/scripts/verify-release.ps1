param(
    [Parameter(Mandatory = $true)][string]$ReleaseDir,
    [string]$ExpectedVersion = '',
    [string]$ManifestPath = '',
    [string]$ManifestOut = '',
    [string]$BuildId = '',
    [string]$GitCommit = 'LOCAL-TEST',
    [string]$BuildDir = '',
    [string]$Flutter = '',
    [switch]$InstalledDirectory,
    [switch]$GenerateManifest,
    [switch]$RequireManifest
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'build-common.ps1')

$ReleaseDir = (Resolve-Path -LiteralPath $ReleaseDir).Path
if ([string]::IsNullOrWhiteSpace($ManifestPath)) {
    $ManifestPath = Join-Path $ReleaseDir 'build-manifest.json'
}

if ([string]::IsNullOrWhiteSpace($ExpectedVersion)) {
    if (Test-Path -LiteralPath $ManifestPath) {
        $manifestHead = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $ExpectedVersion = [string]$manifestHead.app.productVersion
    } else {
        throw 'ExpectedVersion is required when no manifest exists.'
    }
}
$version = Get-VersionInfoFromString -Version $ExpectedVersion

Assert-RequiredReleaseFiles -ReleaseDir $ReleaseDir
Assert-ExeVersion -ReleaseDir $ReleaseDir -Version $version

$flutterVersion = ''
$dartVersion = ''
$nativeFingerprint = ''
if (-not [string]::IsNullOrWhiteSpace($Flutter)) {
    $flutterInfo = Get-FlutterVersionInfo -Flutter $Flutter
    $flutterVersion = $flutterInfo.Flutter
    $dartVersion = $flutterInfo.Dart
    if (-not [string]::IsNullOrWhiteSpace($BuildDir)) {
        $nativeFingerprint = Get-NativeFingerprint `
            -BuildDir $BuildDir `
            -ProductVersion $version.ProductVersion `
            -FlutterVersion $flutterVersion
    }
}

if ($GenerateManifest) {
    if ([string]::IsNullOrWhiteSpace($BuildId)) {
        $BuildId = 'manual-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    }
    $cmakeGenerator = if ([string]::IsNullOrWhiteSpace($BuildDir)) {
        'unknown'
    } else {
        Get-CMakeGenerator -BuildDir $BuildDir
    }
    $manifest = New-BuildManifest `
        -ReleaseDir $ReleaseDir `
        -Version $version `
        -BuildId $BuildId `
        -GitCommit $GitCommit `
        -FlutterVersion $flutterVersion `
        -DartVersion $dartVersion `
        -NativeFingerprint $nativeFingerprint `
        -CMakeGenerator $cmakeGenerator
    $targetManifest = if ([string]::IsNullOrWhiteSpace($ManifestOut)) {
        Join-Path $ReleaseDir 'build-manifest.json'
    } else {
        $ManifestOut
    }
    Write-BuildManifest -Manifest $manifest -Path $targetManifest
    $ManifestPath = $targetManifest
}

if ($RequireManifest -or (Test-Path -LiteralPath $ManifestPath)) {
    $allowedExtraFiles = if ($InstalledDirectory) {
        @('unins000.exe', 'unins000.dat', 'unins000.msg')
    } else {
        @()
    }
    $manifest = Assert-BuildManifest `
        -ReleaseDir $ReleaseDir `
        -ManifestPath $ManifestPath `
        -Version $version `
        -AllowedExtraFiles $allowedExtraFiles
    Write-Host "VERIFIED: version=$($version.ProductVersion) buildId=$($manifest.buildId) artifacts=$($manifest.artifacts.Count)"
} else {
    Write-Host "VERIFIED: version=$($version.ProductVersion) (no manifest requested)"
}
