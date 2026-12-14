param(
    [Parameter(Mandatory = $true)][string]$ReleaseDir,
    [string]$ExpectedVersion = '',
    [string]$ManifestPath = '',
    [string]$ManifestOut = '',
    [string]$MetadataPath = '',
    [string]$BuildId = '',
    [string]$BuildDir = '',
    [string]$Flutter = '',
    [switch]$InstalledDirectory,
    [switch]$GenerateManifest,
    [switch]$RequireManifest,
    [switch]$SkipRuntimeIdentity
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'build-common.ps1')

$ReleaseDir = (Resolve-Path -LiteralPath $ReleaseDir).Path
if ([string]::IsNullOrWhiteSpace($ManifestPath)) {
    $ManifestPath = Join-Path $ReleaseDir 'build-manifest.json'
}

$metadata = $null
if (-not [string]::IsNullOrWhiteSpace($MetadataPath)) {
    $metadata = Read-BuildMetadataFile -Path $MetadataPath
}

if ([string]::IsNullOrWhiteSpace($ExpectedVersion)) {
    if ($null -ne $metadata) {
        $ExpectedVersion = $metadata.version.ProductVersion
    } elseif (Test-Path -LiteralPath $ManifestPath) {
        $manifestHead = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $ExpectedVersion = [string]$manifestHead.app.productVersion
    } else {
        throw 'ExpectedVersion is required when no manifest/metadata exists.'
    }
}
$version = Get-VersionInfoFromString -Version $ExpectedVersion
if ($null -ne $metadata -and
    $metadata.version.ProductVersion -ne $version.ProductVersion) {
    throw "Metadata version $($metadata.version.ProductVersion) does not match expected $($version.ProductVersion)"
}

Assert-RequiredReleaseFiles -ReleaseDir $ReleaseDir
Assert-ExeVersion -ReleaseDir $ReleaseDir -Version $version
if (-not [string]::IsNullOrWhiteSpace($BuildDir)) {
    Assert-FlutterGeneratedVersion -BuildDir $BuildDir -Version $version
}

$flutterVersion = ''
$dartVersion = ''
$nativeFingerprint = ''
$toolchain = $null
if (-not [string]::IsNullOrWhiteSpace($Flutter)) {
    $flutterInfo = Get-FlutterVersionInfo -Flutter $Flutter
    $flutterVersion = $flutterInfo.Flutter
    $dartVersion = $flutterInfo.Dart
    if (-not [string]::IsNullOrWhiteSpace($BuildDir)) {
        $nativeFingerprint = Get-NativeFingerprint `
            -BuildDir $BuildDir `
            -ProductVersion $version.ProductVersion `
            -FlutterVersion $flutterVersion
        $toolchain = Get-ToolchainInfo -FlutterInfo $flutterInfo -BuildDir $BuildDir
    }
}

if ($GenerateManifest) {
    if ($null -eq $metadata) {
        throw '-GenerateManifest requires -MetadataPath; refusing to invent build identity.'
    }
    if ([string]::IsNullOrWhiteSpace($BuildId)) {
        $BuildId = 'manual-' + $metadata.buildTime
    }
    $cmakeGenerator = if ([string]::IsNullOrWhiteSpace($BuildDir)) {
        'unknown'
    } else {
        Get-CMakeGenerator -BuildDir $BuildDir
    }
    $manifest = New-BuildManifest `
        -ReleaseDir $ReleaseDir `
        -Metadata $metadata `
        -BuildId $BuildId `
        -FlutterVersion $flutterVersion `
        -DartVersion $dartVersion `
        -Toolchain $toolchain `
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

$manifest = $null
if (Test-Path -LiteralPath $ManifestPath) {
    $allowedExtraFiles = if ($InstalledDirectory) {
        @('unins000.exe', 'unins000.dat', 'unins000.msg')
    } else {
        @()
    }
    $manifest = Assert-BuildManifest `
        -ReleaseDir $ReleaseDir `
        -ManifestPath $ManifestPath `
        -Version $version `
        -Metadata $metadata `
        -AllowedExtraFiles $allowedExtraFiles
} elseif ($RequireManifest) {
    throw "build manifest missing: $ManifestPath"
}

if (-not $SkipRuntimeIdentity) {
    $expectedIdentity = $null
    if ($null -ne $manifest) {
        $expectedIdentity = [pscustomobject]@{
            mode = [string]$manifest.identity.mode
            versionName = [string]$manifest.identity.versionName
            versionCode = [int]$manifest.identity.versionCode
            releaseTag = [string]$manifest.identity.releaseTag
            buildTime = [int]$manifest.identity.buildTime
            commitHash = [string]$manifest.identity.commitHash
            dirty = ConvertTo-BuildBool -Value $manifest.identity.dirty -Context 'manifest identity.dirty'
        }
    } elseif ($null -ne $metadata) {
        $expectedIdentity = $metadata
    } else {
        throw 'Runtime identity verification requires a manifest or -MetadataPath.'
    }

    $probePath = Join-Path ([IO.Path]::GetTempPath()) (
        'pili_verify_identity.' + $PID + '.' + [Guid]::NewGuid().ToString('N') + '.json'
    )
    try {
        $identity = Invoke-BuildIdentityProbe `
            -ExePath (Join-Path $ReleaseDir 'piliplus.exe') `
            -WorkingDirectory $ReleaseDir `
            -OutputPath $probePath
        Assert-BuildIdentityMatchesMetadata `
            -Identity $identity `
            -Metadata $expectedIdentity `
            -Context 'Final executable BuildConfig'
    } finally {
        if (Test-Path -LiteralPath $probePath) {
            Remove-Item -LiteralPath $probePath -Force
        }
    }
} else {
    Write-Warning 'Runtime BuildConfig verification skipped by -SkipRuntimeIdentity.'
}

$runtimeStatus = if ($SkipRuntimeIdentity) { 'skipped' } else { 'verified' }
if ($null -ne $manifest) {
    Write-Host "VERIFIED: version=$($version.ProductVersion) buildId=$($manifest.buildId) mode=$($manifest.identity.mode) tag='$($manifest.identity.releaseTag)' commit=$($manifest.identity.commitHash) dirty=$($manifest.identity.dirty) artifacts=$($manifest.artifacts.Count) runtimeIdentity=$runtimeStatus"
} else {
    Write-Host "VERIFIED: version=$($version.ProductVersion) runtimeIdentity=$runtimeStatus (no manifest requested)"
}
