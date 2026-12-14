param(
    [string]$BuildDir = (Get-Location).Path,
    [string]$SourceRoot = '',
    [ValidateSet('Local', 'Official')]
    [string]$BuildMode = 'Local',
    [string]$Flutter = 'flutter',
    [string]$StagingDir = '',
    [int]$BuildCode = 0,
    [string]$GitCommit = '',
    [string]$Tag = '',
    [object]$Dirty = $null,
    [switch]$ForceNativeClean,
    [switch]$PlanOnly
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'build-common.ps1')

$BuildDir = (Resolve-Path -LiteralPath $BuildDir).Path
$sourceRootResolved = if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
    ''
} else {
    (Resolve-Path -LiteralPath $SourceRoot).Path
}
$versionRoot = if ([string]::IsNullOrWhiteSpace($sourceRootResolved)) {
    $BuildDir
} else {
    $sourceRootResolved
}
$version = Get-PubspecVersionInfo -PubspecPath (Join-Path $versionRoot 'pubspec.yaml')
$buildVersion = Get-PubspecVersionInfo -PubspecPath (Join-Path $BuildDir 'pubspec.yaml')
if ($version.ProductVersion -ne $buildVersion.ProductVersion) {
    throw "Version source mismatch: SourceRoot=$($version.ProductVersion) BuildDir=$($buildVersion.ProductVersion). Sync pubspec.yaml and generated build inputs before building."
}

if ($BuildMode -eq 'Official') {
    if ($BuildCode -ne 0) {
        throw 'Official build forbids -BuildCode; use pubspec build number or full Git history.'
    }
    if (-not [string]::IsNullOrWhiteSpace($GitCommit)) {
        throw 'Official build forbids -GitCommit; commit must come from the real Git worktree.'
    }
    if ($null -ne $Dirty) {
        throw 'Official build forbids -Dirty; dirty state must come from the real Git worktree.'
    }
    if (-not [string]::IsNullOrWhiteSpace($SourceRoot)) {
        throw 'Official build must compile BuildDir itself; -SourceRoot is Local-only.'
    }
}

$metadata = New-BuildMetadata `
    -BuildMode $BuildMode `
    -VersionName $version.ProductVersion `
    -VersionCode $BuildCode `
    -Tag $Tag `
    -SourceRoot $SourceRoot `
    -BuildDir $BuildDir `
    -CommitHash $GitCommit `
    -Dirty $Dirty
$flutterInfo = Get-FlutterVersionInfo -Flutter $Flutter
$toolchain = Get-ToolchainInfo -FlutterInfo $flutterInfo -BuildDir $BuildDir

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
$releaseDir = Join-Path $BuildDir 'build\windows\x64\runner\Release'
$nativeDir = Join-Path $BuildDir 'build\windows\x64\runner\piliplus.dir'
$nativeExe = Join-Path $releaseDir 'piliplus.exe'
$hasExistingNative = (Test-Path -LiteralPath $nativeDir) -or (Test-Path -LiteralPath $nativeExe)
$fingerprintChanged = $previous -ne $fingerprint
$isFirstBuild = [string]::IsNullOrWhiteSpace($previous) -and -not $hasExistingNative
$requiresNativeClean = $hasExistingNative -and ($fingerprintChanged -or $ForceNativeClean)
$canBuild = $isFirstBuild -or (-not $fingerprintChanged) -or $ForceNativeClean
$wouldCleanNative = $ForceNativeClean -and $hasExistingNative
$cleanupPerformed = $false

if ($PlanOnly) {
    [pscustomobject]@{
        version = $version.ProductVersion
        mode = $metadata.mode
        tag = $metadata.releaseTag
        commit = $metadata.commitHash
        dirty = $metadata.dirty
        versionCode = $metadata.versionCode
        buildTime = $metadata.buildTime
        toolchainFingerprint = $toolchain.Fingerprint
        frameworkRevision = $toolchain.FrameworkRevision
        engineRevision = $toolchain.EngineRevision
        flutter = $flutterInfo.Flutter
        dart = $flutterInfo.Dart
        nativeFingerprint = $fingerprint
        previousFingerprint = $previous
        fingerprintChanged = $fingerprintChanged
        isFirstBuild = $isFirstBuild
        hasExistingNative = $hasExistingNative
        requiresNativeClean = $requiresNativeClean
        wouldCleanNative = $wouldCleanNative
        canBuild = $canBuild
    } | ConvertTo-Json -Depth 4
    return
}

if (-not $canBuild) {
    throw @"
Native fingerprint changed; refusing to delete existing build outputs.
  native dir:   $nativeDir
  release exe:  $nativeExe
  relative:     build\windows\x64\runner\piliplus.dir
  relative:     build\windows\x64\runner\Release\piliplus.exe

Use a new -BuildDir, or explicitly pass -ForceNativeClean after confirming deletion.
"@
}

$buildLock = Enter-BuildLock -BuildDir $BuildDir
try {
$buildId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $PID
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

if ($wouldCleanNative) {
    Write-Host "Explicit -ForceNativeClean: removing existing native outputs."
    if (Test-Path -LiteralPath $nativeDir) {
        Remove-Item -LiteralPath $nativeDir -Recurse -Force
        $cleanupPerformed = $true
    }
    if (Test-Path -LiteralPath $nativeExe) {
        Remove-Item -LiteralPath $nativeExe -Force
        $cleanupPerformed = $true
    }
}

$metadataPath = Join-Path ([IO.Path]::GetTempPath()) "pili_release.$buildId.json"
$probePath = Join-Path ([IO.Path]::GetTempPath()) "pili_identity.$buildId.json"
$flutterInvocation = $Flutter
if (Test-Path -LiteralPath $Flutter) {
    $flutterInvocation = (Resolve-Path -LiteralPath $Flutter).Path
}
try {
    Write-BuildMetadataFile -Metadata $metadata -Path $metadataPath

    Push-Location -LiteralPath $BuildDir
    try {
        & $flutterInvocation build windows --release --no-pub "--dart-define-from-file=$metadataPath"
        $flutterExitCode = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    if ($flutterExitCode -ne 0) {
        throw "flutter build windows failed with exit code $flutterExitCode"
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
    Assert-FlutterGeneratedVersion -BuildDir $BuildDir -Version $version
    Assert-ExeVersion -ReleaseDir $stagingDir -Version $version

    $identity = Invoke-BuildIdentityProbe `
        -ExePath (Join-Path $stagingDir 'piliplus.exe') `
        -WorkingDirectory $stagingDir `
        -OutputPath $probePath
    Assert-BuildIdentityMatchesMetadata -Identity $identity -Metadata $metadata

    $manifest = New-BuildManifest `
        -ReleaseDir $stagingDir `
        -Metadata $metadata `
        -BuildId $buildId `
        -FlutterVersion $flutterInfo.Flutter `
        -DartVersion $flutterInfo.Dart `
        -Toolchain $toolchain `
        -NativeFingerprint $fingerprint `
        -CMakeGenerator (Get-CMakeGenerator -BuildDir $BuildDir)
    $manifestPath = Join-Path $stagingDir 'build-manifest.json'
    Write-BuildManifest -Manifest $manifest -Path $manifestPath
    Assert-BuildManifest `
        -ReleaseDir $stagingDir `
        -ManifestPath $manifestPath `
        -Version $version `
        -Metadata $metadata

    New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
    Set-Content -LiteralPath $statePath -Value $fingerprint -Encoding ASCII

    [pscustomobject]@{
        buildId = $buildId
        version = $version.ProductVersion
        mode = $metadata.mode
        tag = $metadata.releaseTag
        commit = $metadata.commitHash
        dirty = $metadata.dirty
        buildTime = $metadata.buildTime
        toolchainFingerprint = $toolchain.Fingerprint
        staging = $stagingDir
        manifest = $manifestPath
        nativeFingerprint = $fingerprint
        nativeCleaned = $cleanupPerformed
    } | ConvertTo-Json -Depth 4
} finally {
    if (Test-Path -LiteralPath $metadataPath) {
        Remove-Item -LiteralPath $metadataPath -Force
    }
    if (Test-Path -LiteralPath $probePath) {
        Remove-Item -LiteralPath $probePath -Force
    }
}
} finally {
    Exit-BuildLock -Lock $buildLock
}
