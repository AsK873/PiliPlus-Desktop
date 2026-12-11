param(
    [string]$BuildDir = (Get-Location).Path,
    [string]$Flutter = 'flutter',
    [string]$StagingDir = '',
    [int]$BuildCode = 1,
    [string]$GitCommit = 'LOCAL-TEST',
    [string]$Tag = '',
    [switch]$ForceNativeClean,
    [switch]$PlanOnly
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'build-common.ps1')

$BuildDir = (Resolve-Path -LiteralPath $BuildDir).Path
$pubspec = Join-Path $BuildDir 'pubspec.yaml'
$version = Get-PubspecVersionInfo -PubspecPath $pubspec
$flutterInfo = Get-FlutterVersionInfo -Flutter $Flutter

$fingerprint = Get-NativeFingerprint `
    -BuildDir $BuildDir `
    -ProductVersion $version.ProductVersion `
    -FlutterVersion $flutterInfo.Flutter

$stateDir = Join-Path $BuildDir '.build-cache'
$statePath = Join-Path $stateDir 'native-fingerprint.sha'
$previous = if (Test-Path -LiteralPath $statePath) {
    (Get-Content -LiteralPath $statePath -Raw).Trim()
} else {
    ''
}
$needsNativeClean = $ForceNativeClean -or $previous -ne $fingerprint

if ($PlanOnly) {
    [pscustomobject]@{
        version = $version.ProductVersion
        flutter = $flutterInfo.Flutter
        dart = $flutterInfo.Dart
        nativeFingerprint = $fingerprint
        previousFingerprint = $previous
        wouldCleanNative = $needsNativeClean
    } | ConvertTo-Json -Depth 4
    return
}

$buildLock = Enter-BuildLock -BuildDir $BuildDir
try {
$buildId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $PID
$releaseDir = Join-Path $BuildDir 'build\windows\x64\runner\Release'
if ([string]::IsNullOrWhiteSpace($StagingDir)) {
    $stagingDir = Join-Path (Join-Path $BuildDir 'build-staging') $buildId
} else {
    if (Test-Path -LiteralPath $StagingDir) {
        throw "Staging already exists: $StagingDir"
    }
    $stagingDir = [IO.Path]::GetFullPath($StagingDir)
}
if (Test-Path -LiteralPath $stagingDir) {
    throw "Staging already exists: $stagingDir"
}

if ($needsNativeClean) {
    Write-Host "Native fingerprint changed; forcing native relink."
    $nativeDir = Join-Path $BuildDir 'build\windows\x64\runner\piliplus.dir'
    $nativeExe = Join-Path $releaseDir 'piliplus.exe'
    if (Test-Path -LiteralPath $nativeDir) {
        Remove-Item -LiteralPath $nativeDir -Recurse -Force
    }
    if (Test-Path -LiteralPath $nativeExe) {
        Remove-Item -LiteralPath $nativeExe -Force
    }
}

$metadataPath = Join-Path ([IO.Path]::GetTempPath()) "pili_release.$buildId.json"
try {
    [ordered]@{
        'pili.name' = $version.Marketing
        'pili.code' = $BuildCode
        'pili.hash' = $GitCommit
        'pili.time' = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        'pili.tag' = $Tag
    } | ConvertTo-Json -Compress | Set-Content -LiteralPath $metadataPath -Encoding UTF8

    & $Flutter build windows --release --no-pub "--dart-define-from-file=$metadataPath"
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows failed with exit code $LASTEXITCODE"
    }

    if (-not (Test-Path -LiteralPath $releaseDir)) {
        throw "Release directory missing after build: $releaseDir"
    }

    # Recompute after the build so generated plugin registration/config files
    # that Flutter may refresh during the build are part of the persisted state.
    $fingerprint = Get-NativeFingerprint `
        -BuildDir $BuildDir `
        -ProductVersion $version.ProductVersion `
        -FlutterVersion $flutterInfo.Flutter

    New-Item -ItemType Directory -Force -Path $stagingDir | Out-Null
    Get-ChildItem -LiteralPath $releaseDir -Force |
        Copy-Item -Destination $stagingDir -Recurse -Force

    Assert-RequiredReleaseFiles -ReleaseDir $stagingDir
    Assert-ExeVersion -ReleaseDir $stagingDir -Version $version

    $manifest = New-BuildManifest `
        -ReleaseDir $stagingDir `
        -Version $version `
        -BuildId $buildId `
        -GitCommit $GitCommit `
        -FlutterVersion $flutterInfo.Flutter `
        -DartVersion $flutterInfo.Dart `
        -NativeFingerprint $fingerprint `
        -CMakeGenerator (Get-CMakeGenerator -BuildDir $BuildDir)
    $manifestPath = Join-Path $stagingDir 'build-manifest.json'
    Write-BuildManifest -Manifest $manifest -Path $manifestPath
    Assert-BuildManifest -ReleaseDir $stagingDir -ManifestPath $manifestPath -Version $version

    New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
    Set-Content -LiteralPath $statePath -Value $fingerprint -Encoding ASCII

    [pscustomobject]@{
        buildId = $buildId
        version = $version.ProductVersion
        staging = $stagingDir
        manifest = $manifestPath
        nativeFingerprint = $fingerprint
        nativeCleaned = $needsNativeClean
    } | ConvertTo-Json -Depth 4
} finally {
    if (Test-Path -LiteralPath $metadataPath) {
        Remove-Item -LiteralPath $metadataPath -Force
    }
}
} finally {
    Exit-BuildLock -Lock $buildLock
}
