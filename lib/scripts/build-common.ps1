# Shared Windows release helpers.
# Requires PowerShell 5.1+.

function Get-VersionInfoFromString {
    param([Parameter(Mandatory = $true)][string]$Version)

    $match = [regex]::Match(
        $Version.Trim(),
        '^([0-9]+)\.([0-9]+)\.([0-9]+)(?:\+([0-9]+))?$'
    )
    if (-not $match.Success) {
        throw "Invalid version: $Version"
    }

    $buildNumber = if ([string]::IsNullOrWhiteSpace($match.Groups[4].Value)) {
        0
    } else {
        [int]$match.Groups[4].Value
    }
    $productVersion = if ($buildNumber -eq 0) {
        $match.Groups[1].Value + '.' + $match.Groups[2].Value + '.' + $match.Groups[3].Value
    } else {
        $match.Groups[1].Value + '.' + $match.Groups[2].Value + '.' + $match.Groups[3].Value + '+' + $buildNumber
    }

    [pscustomobject]@{
        Marketing = $match.Groups[1].Value + '.' + $match.Groups[2].Value + '.' + $match.Groups[3].Value
        Major = [int]$match.Groups[1].Value
        Minor = [int]$match.Groups[2].Value
        Patch = [int]$match.Groups[3].Value
        BuildNumber = $buildNumber
        ProductVersion = $productVersion
    }
}

function Get-PubspecVersionInfo {
    param([Parameter(Mandatory = $true)][string]$PubspecPath)

    if (-not (Test-Path -LiteralPath $PubspecPath)) {
        throw "pubspec not found: $PubspecPath"
    }
    $text = Get-Content -LiteralPath $PubspecPath -Raw -Encoding UTF8
    $match = [regex]::Match(
        $text,
        '(?m)^\s*version:\s*([0-9]+\.[0-9]+\.[0-9]+(?:\+[0-9]+)?)\s*$'
    )
    if (-not $match.Success) {
        throw "version not found in $PubspecPath"
    }
    Get-VersionInfoFromString -Version $match.Groups[1].Value
}

function Assert-CommitHash {
    param(
        [Parameter(Mandatory = $true)][string]$CommitHash,
        [string]$Context = 'commit'
    )
    if ($CommitHash -notmatch '^[0-9a-fA-F]{40}$') {
        throw "$Context must be a 40-character Git commit hash, got '$CommitHash'"
    }
}

function Get-GitBuildState {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)

    $root = (Resolve-Path -LiteralPath $RepoRoot).Path
    $gitDir = Join-Path $root '.git'
    if (-not (Test-Path -LiteralPath $gitDir)) {
        throw "Not a Git work tree (missing .git): $root"
    }

    $commit = (& git -C $root rev-parse HEAD 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "git rev-parse HEAD failed in $root`: $commit"
    }
    Assert-CommitHash -CommitHash $commit -Context 'HEAD commit'

    $countText = (& git -C $root rev-list --count HEAD 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "git rev-list --count HEAD failed in $root`: $countText"
    }
    $count = [int]$countText
    if ($count -lt 1) {
        throw "Invalid Git commit count in $root`: $countText"
    }

    $shallowText = (& git -C $root rev-parse --is-shallow-repository 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "git rev-parse --is-shallow-repository failed in $root`: $shallowText"
    }

    $status = (& git -C $root status --porcelain --untracked-files=normal 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw "git status failed in $root`: $status"
    }

    [pscustomobject]@{
        Commit = $commit.ToLowerInvariant()
        Dirty = -not [string]::IsNullOrWhiteSpace($status)
        CommitCount = $count
        IsShallow = $shallowText -eq 'true'
        RepoRoot = $root
    }
}

function ConvertTo-BuildBool {
    param(
        [Parameter(Mandatory = $true)]$Value,
        [string]$Context = 'dirty'
    )
    if ($Value -is [bool]) { return [bool]$Value }
    $text = ([string]$Value).Trim().ToLowerInvariant()
    if ($text -eq 'true' -or $text -eq '1') { return $true }
    if ($text -eq 'false' -or $text -eq '0') { return $false }
    throw "$Context must be true or false, got '$Value'"
}

function Assert-BuildTime {
    param(
        [Parameter(Mandatory = $true)][int]$BuildTime,
        [string]$Context = 'build time'
    )
    # Valid range is 2020-01-01 .. 2100-01-01. Zero means "not supplied".
    if ($BuildTime -le 1577836800 -or $BuildTime -ge 4102444800) {
        throw "$Context is not a valid Unix time in 2020..2100: $BuildTime"
    }
}

function Assert-OfficialReleaseTag {
    param(
        [Parameter(Mandatory = $true)][string]$Tag,
        [Parameter(Mandatory = $true)][string]$VersionName
    )

    $raw = $Tag.Trim()
    if ([string]::IsNullOrWhiteSpace($raw)) {
        throw 'Official build requires a non-empty Release tag.'
    }
    if ($raw -match '(?i)snapshot') {
        throw "Official Release tag must not be a snapshot: '$Tag'"
    }
    # Confirmed policy: bare x.y.z only. Do not accept v-prefixed or prerelease tags.
    if ($raw -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') {
        throw "Official Release tag must be a bare x.y.z version, got '$Tag'"
    }

    $version = Get-VersionInfoFromString -Version $VersionName
    if ($raw -ne $version.Marketing) {
        throw "Official Release tag '$raw' does not match pubspec version '$($version.Marketing)'"
    }

    [pscustomobject]@{
        Raw = $raw
        Normalized = $raw
    }
}

function Assert-GitTagAtHead {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string]$Tag,
        [Parameter(Mandatory = $true)][string]$Commit
    )

    $root = (Resolve-Path -LiteralPath $RepoRoot).Path
    $tagCommit = (& git -C $root rev-parse "refs/tags/$Tag^{commit}" 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "Official Release tag '$Tag' does not exist in $root`: $tagCommit"
    }
    if ($tagCommit.ToLowerInvariant() -ne $Commit.ToLowerInvariant()) {
        throw "Official Release tag '$Tag' points to $tagCommit, but build HEAD is $Commit"
    }
}

function New-BuildMetadata {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Local', 'Official')]
        [string]$BuildMode,

        [Parameter(Mandatory = $true)][string]$VersionName,
        [int]$VersionCode = 0,
        [string]$Tag = '',
        [int]$BuildTime = 0,
        [string]$CommitHash = '',
        [string]$SourceRoot = '',
        [string]$BuildDir = '',
        [object]$Dirty = $null
    )

    $version = Get-VersionInfoFromString -Version $VersionName
    $buildRoot = if ([string]::IsNullOrWhiteSpace($BuildDir)) {
        ''
    } else {
        (Resolve-Path -LiteralPath $BuildDir).Path
    }
    $sourceRoot = if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
        ''
    } else {
        (Resolve-Path -LiteralPath $SourceRoot).Path
    }

    if ($BuildMode -eq 'Official') {
        if ([string]::IsNullOrWhiteSpace($buildRoot)) {
            throw 'Official build requires -BuildDir pointing to the actual Git worktree being compiled.'
        }
        if (-not [string]::IsNullOrWhiteSpace($sourceRoot) -and $sourceRoot -ne $buildRoot) {
            throw "Official build cannot use SourceRoot '$sourceRoot' for identity and BuildDir '$buildRoot' for compile input."
        }
        if (-not [string]::IsNullOrWhiteSpace($CommitHash)) {
            throw 'Official build forbids -GitCommit; commit must come from the real Git worktree.'
        }
        if ($null -ne $Dirty) {
            throw 'Official build forbids -Dirty; dirty state must come from the real Git worktree.'
        }
        if ($VersionCode -ne 0) {
            throw 'Official build forbids -BuildCode; versionCode is derived from pubspec build number or full Git history.'
        }
        $repoRoot = $buildRoot
        if (-not (Test-Path -LiteralPath (Join-Path $repoRoot '.git'))) {
            throw "Official build requires a real Git worktree at BuildDir: $repoRoot"
        }
    } else {
        if (-not [string]::IsNullOrWhiteSpace($sourceRoot)) {
            $repoRoot = $sourceRoot
        } elseif (-not [string]::IsNullOrWhiteSpace($buildRoot) -and
            (Test-Path -LiteralPath (Join-Path $buildRoot '.git'))) {
            $repoRoot = $buildRoot
        } else {
            $repoRoot = ''
        }
    }

    $actualCommit = ''
    $actualDirty = $null
    $commitCount = 0
    $isShallow = $false
    if (-not [string]::IsNullOrWhiteSpace($repoRoot)) {
        $gitState = Get-GitBuildState -RepoRoot $repoRoot
        $actualCommit = $gitState.Commit
        $actualDirty = [bool]$gitState.Dirty
        $commitCount = [int]$gitState.CommitCount
        $isShallow = [bool]$gitState.IsShallow
        if ($BuildMode -eq 'Official' -and $isShallow) {
            throw 'Official build requires full Git history; shallow checkout is not allowed.'
        }
        if (-not [string]::IsNullOrWhiteSpace($CommitHash) -and
            $CommitHash.Trim().ToLowerInvariant() -ne $actualCommit) {
            throw "Explicit commit '$CommitHash' does not match $repoRoot HEAD '$actualCommit'"
        }
        if ($null -ne $Dirty) {
            $explicitDirty = ConvertTo-BuildBool -Value $Dirty
            if ($explicitDirty -ne $actualDirty) {
                throw "Explicit dirty=$explicitDirty does not match Git worktree state $actualDirty in $repoRoot"
            }
        }
    } else {
        if ($BuildMode -eq 'Official') {
            throw 'Official build requires a real Git worktree.'
        }
        if ([string]::IsNullOrWhiteSpace($CommitHash)) {
            throw 'Local build without Git requires -GitCommit (and -Dirty).'
        }
        Assert-CommitHash -CommitHash $CommitHash -Context 'GitCommit'
        $actualCommit = $CommitHash.Trim().ToLowerInvariant()
        if ($null -eq $Dirty) {
            throw 'Local build without Git requires -Dirty true|false with -GitCommit.'
        }
        $actualDirty = ConvertTo-BuildBool -Value $Dirty
    }

    if ($BuildMode -eq 'Official') {
        if ($version.BuildNumber -gt 0) {
            $VersionCode = [int]$version.BuildNumber
        } else {
            $VersionCode = $commitCount
        }
        if ($VersionCode -lt 1) {
            throw 'Official versionCode could not be derived from pubspec build number or Git history.'
        }
    } elseif ($VersionCode -eq 0) {
        if ($version.BuildNumber -gt 0) {
            $VersionCode = [int]$version.BuildNumber
        } elseif ($commitCount -gt 0) {
            $VersionCode = $commitCount
        } else {
            throw 'Local versionCode is required when no pubspec build number or Git history is available.'
        }
    }
    if ($VersionCode -lt 1) {
        throw "VersionCode must be >= 1, got $VersionCode"
    }

    if ($BuildTime -eq 0) {
        $BuildTime = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    }
    Assert-BuildTime -BuildTime $BuildTime

    $trimmedTag = $Tag.Trim()
    if ($BuildMode -eq 'Official') {
        $tagInfo = Assert-OfficialReleaseTag -Tag $trimmedTag -VersionName $VersionName
        $trimmedTag = $tagInfo.Raw
        if ($actualDirty) {
            throw 'Official build requires a clean Git worktree; commit or revert changes first.'
        }
        Assert-GitTagAtHead -RepoRoot $repoRoot -Tag $trimmedTag -Commit $actualCommit
    } else {
        if (-not [string]::IsNullOrWhiteSpace($trimmedTag)) {
            throw 'Local build must not carry a Release tag; use -BuildMode Official -Tag <tag>.'
        }
        $trimmedTag = ''
    }

    [pscustomobject]@{
        mode = $BuildMode
        versionName = $version.Marketing
        versionCode = [int]$VersionCode
        releaseTag = $trimmedTag
        buildTime = [int]$BuildTime
        commitHash = $actualCommit
        dirty = [bool]$actualDirty
        repoRoot = $repoRoot
        version = $version
    }
}

function Write-BuildMetadataFile {
    param(
        [Parameter(Mandatory = $true)]$Metadata,
        [Parameter(Mandatory = $true)][string]$Path
    )
    [ordered]@{
        'pili.name' = $Metadata.versionName
        'pili.productVersion' = $Metadata.version.ProductVersion
        'pili.buildNumber' = [int]$Metadata.version.BuildNumber
        'pili.code' = [int]$Metadata.versionCode
        'pili.hash' = $Metadata.commitHash
        'pili.time' = [int]$Metadata.buildTime
        'pili.tag' = $Metadata.releaseTag
        'pili.mode' = $Metadata.mode
        'pili.dirty' = [bool]$Metadata.dirty
    } | ConvertTo-Json -Compress | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Read-BuildMetadataFile {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Build metadata missing: $Path"
    }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    $mode = [string]$raw.'pili.mode'
    if ([string]::IsNullOrWhiteSpace($mode) -and $raw.PSObject.Properties.Name -contains 'mode') {
        $mode = [string]$raw.mode
    }
    $name = [string]$raw.'pili.name'
    if ([string]::IsNullOrWhiteSpace($name) -and $raw.PSObject.Properties.Name -contains 'versionName') {
        $name = [string]$raw.versionName
    }
    $code = if ($null -ne $raw.'pili.code') { [int]$raw.'pili.code' } else { [int]$raw.versionCode }
    $productVersion = [string]$raw.'pili.productVersion'
    if ([string]::IsNullOrWhiteSpace($productVersion)) {
        $buildNumber = if ($null -ne $raw.'pili.buildNumber') {
            [int]$raw.'pili.buildNumber'
        } elseif ($null -ne $raw.buildNumber) {
            [int]$raw.buildNumber
        } else {
            0
        }
        $productVersion = if ($buildNumber -gt 0) { "$name+$buildNumber" } else { $name }
    }
    $hash = [string]$raw.'pili.hash'
    if ([string]::IsNullOrWhiteSpace($hash) -and $raw.PSObject.Properties.Name -contains 'commitHash') {
        $hash = [string]$raw.commitHash
    }
    $time = if ($null -ne $raw.'pili.time') { [int]$raw.'pili.time' } else { [int]$raw.buildTime }
    $tag = [string]$raw.'pili.tag'
    if ([string]::IsNullOrWhiteSpace($tag) -and $raw.PSObject.Properties.Name -contains 'releaseTag') {
        $tag = [string]$raw.releaseTag
    }
    $dirtyValue = if ($null -ne $raw.'pili.dirty') { $raw.'pili.dirty' } else { $raw.dirty }

    if ($mode -notin @('Local', 'Official')) {
        throw "Build metadata has invalid mode '$mode': $Path"
    }
    $version = Get-VersionInfoFromString -Version $productVersion
    $name = $version.Marketing
    if ($code -lt 1) {
        throw "Build metadata versionCode must be >= 1: $Path"
    }
    Assert-CommitHash -CommitHash $hash -Context "Build metadata commit in $Path"
    Assert-BuildTime -BuildTime $time -Context "Build metadata buildTime in $Path"
    $dirty = ConvertTo-BuildBool -Value $dirtyValue -Context 'Build metadata dirty'
    if ($mode -eq 'Official') {
        Assert-OfficialReleaseTag -Tag $tag -VersionName $name | Out-Null
        if ($dirty) {
            throw "Official build metadata cannot be dirty: $Path"
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($tag)) {
        throw "Local build metadata must not carry a Release tag: $Path"
    }

    [pscustomobject]@{
        mode = $mode
        versionName = $version.Marketing
        versionCode = $code
        releaseTag = $tag
        buildTime = $time
        commitHash = $hash.ToLowerInvariant()
        dirty = $dirty
        repoRoot = ''
        version = $version
    }
}

function Assert-BuildMetadataMatches {
    param(
        [Parameter(Mandatory = $true)]$Expected,
        [Parameter(Mandatory = $true)]$Actual,
        [string]$Context = 'build metadata'
    )
    if ($Expected.mode -ne $Actual.mode) {
        throw "$Context mode mismatch: expected=$($Expected.mode) actual=$($Actual.mode)"
    }
    if ($Expected.versionName -ne $Actual.versionName) {
        throw "$Context versionName mismatch: expected=$($Expected.versionName) actual=$($Actual.versionName)"
    }
    if ([int]$Expected.versionCode -ne [int]$Actual.versionCode) {
        throw "$Context versionCode mismatch: expected=$($Expected.versionCode) actual=$($Actual.versionCode)"
    }
    if ([string]$Expected.releaseTag -ne [string]$Actual.releaseTag) {
        throw "$Context releaseTag mismatch: expected='$($Expected.releaseTag)' actual='$($Actual.releaseTag)'"
    }
    if ([int]$Expected.buildTime -ne [int]$Actual.buildTime) {
        throw "$Context buildTime mismatch: expected=$($Expected.buildTime) actual=$($Actual.buildTime)"
    }
    if ($Expected.commitHash.ToLowerInvariant() -ne $Actual.commitHash.ToLowerInvariant()) {
        throw "$Context commitHash mismatch: expected=$($Expected.commitHash) actual=$($Actual.commitHash)"
    }
    if ([bool]$Expected.dirty -ne [bool]$Actual.dirty) {
        throw "$Context dirty mismatch: expected=$($Expected.dirty) actual=$($Actual.dirty)"
    }
}

function Invoke-BuildIdentityProbe {
    param(
        [Parameter(Mandatory = $true)][string]$ExePath,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory,
        [Parameter(Mandatory = $true)][string]$OutputPath,
        [int]$TimeoutSeconds = 60
    )

    if (-not (Test-Path -LiteralPath $ExePath)) {
        throw "Executable missing for build identity probe: $ExePath"
    }
    if (Test-Path -LiteralPath $OutputPath) {
        Remove-Item -LiteralPath $OutputPath -Force
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = (Resolve-Path -LiteralPath $ExePath).Path
    $psi.Arguments = '--build-identity-out="' + $OutputPath + '"'
    $psi.WorkingDirectory = (Resolve-Path -LiteralPath $WorkingDirectory).Path
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true

    $process = [System.Diagnostics.Process]::Start($psi)
    $identity = $null
    try {
        $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
        while ([DateTime]::UtcNow -lt $deadline) {
            if (Test-Path -LiteralPath $OutputPath) {
                try {
                    $candidate = Get-Content -LiteralPath $OutputPath -Raw -Encoding UTF8 -ErrorAction Stop |
                        ConvertFrom-Json
                    $hasAllFields = $true
                    foreach ($field in @('versionName', 'versionCode', 'releaseTag', 'buildTime', 'commitHash', 'buildMode', 'dirty')) {
                        if (-not ($candidate.PSObject.Properties.Name -contains $field)) {
                            $hasAllFields = $false
                            break
                        }
                    }
                    if ($hasAllFields) {
                        $identity = $candidate
                        break
                    }
                } catch {
                    # The executable may still be writing the file; retry.
                }
            }
            if ($process.HasExited) {
                break
            }
            Start-Sleep -Milliseconds 100
        }

        if ($null -eq $identity) {
            $exitText = if ($process.HasExited) { "exit=$($process.ExitCode)" } else { 'still running' }
            throw "Build identity probe produced no valid output ($exitText): $ExePath"
        }
    } finally {
        if (-not $process.HasExited) {
            try { $process.Kill() } catch {}
            try { $process.WaitForExit(5000) | Out-Null } catch {}
        }
        $process.Dispose()
    }

    $identity
}

function Assert-BuildIdentityMatchesMetadata {
    param(
        [Parameter(Mandatory = $true)]$Identity,
        [Parameter(Mandatory = $true)]$Metadata,
        [string]$Context = 'runtime BuildConfig'
    )
    $actual = [pscustomobject]@{
        mode = [string]$Identity.buildMode
        versionName = [string]$Identity.versionName
        versionCode = [int]$Identity.versionCode
        releaseTag = [string]$Identity.releaseTag
        buildTime = [int]$Identity.buildTime
        commitHash = [string]$Identity.commitHash
        dirty = ConvertTo-BuildBool -Value $Identity.dirty -Context 'runtime dirty'
    }
    Assert-BuildMetadataMatches -Expected $Metadata -Actual $actual -Context $Context
}

function Get-FlutterVersionInfo {

    param([Parameter(Mandatory = $true)][string]$Flutter)

    $raw = & $Flutter --version --machine 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "flutter --version failed: $raw"
    }
    try {
        $json = $raw | ConvertFrom-Json
    } catch {
        throw "Unable to parse flutter --version: $raw"
    }

    [pscustomobject]@{
        Flutter = [string]$json.frameworkVersion
        Dart = [string]$json.dartSdkVersion
        FrameworkRevision = [string]$json.frameworkRevision
        EngineRevision = [string]$json.engineRevision
        FlutterRoot = [string]$json.flutterRoot
        Raw = $raw.Trim()
    }
}

function Get-TextSha256 {
    param([Parameter(Mandatory = $true)][string]$Text)
    $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $digest = $sha.ComputeHash($bytes)
        return (($digest | ForEach-Object { $_.ToString('x2') }) -join '')
    } finally {
        $sha.Dispose()
    }
}

function Get-ToolchainInfo {
    param(
        [Parameter(Mandatory = $true)]$FlutterInfo,
        [Parameter(Mandatory = $true)][string]$BuildDir
    )

    $root = (Resolve-Path -LiteralPath $BuildDir).Path
    $patchInputs = New-Object System.Collections.Generic.List[string]

    $patchScript = Join-Path $root 'lib\scripts\patch.ps1'
    if (Test-Path -LiteralPath $patchScript) {
        $rel = $patchScript.Substring($root.Length + 1).Replace('\', '/')
        $hash = (Get-FileHash -LiteralPath $patchScript -Algorithm SHA256).Hash
        $patchInputs.Add("$rel|$hash")
    }

    $scriptsDir = Join-Path $root 'lib\scripts'
    if (Test-Path -LiteralPath $scriptsDir) {
        Get-ChildItem -LiteralPath $scriptsDir -Recurse -File -Filter '*.patch' |
            Sort-Object FullName |
            ForEach-Object {
                $rel = $_.FullName.Substring($root.Length + 1).Replace('\', '/')
                $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
                $patchInputs.Add("$rel|$hash")
            }
    }
    $patchSetSha256 = Get-TextSha256 -Text ($patchInputs -join "`n")
    $dependencyLockSha256 = ''
    $lockPath = Join-Path $root 'pubspec.lock'
    if (Test-Path -LiteralPath $lockPath) {
        $dependencyLockSha256 = (Get-FileHash -LiteralPath $lockPath -Algorithm SHA256).Hash
    }

    $flutterSdkDirty = 'unknown'
    $flutterSdkStatusSha256 = ''
    $flutterRoot = [string]$FlutterInfo.FlutterRoot
    if (-not [string]::IsNullOrWhiteSpace($flutterRoot) -and
        (Test-Path -LiteralPath (Join-Path $flutterRoot '.git'))) {
        $status = (& git -C $flutterRoot status --porcelain --untracked-files=normal 2>&1 | Out-String)
        if ($LASTEXITCODE -eq 0) {
            $flutterSdkDirty = -not [string]::IsNullOrWhiteSpace($status)
            $flutterSdkStatusSha256 = Get-TextSha256 -Text $status
        }
    }

    $payload = [ordered]@{
        flutterVersion = [string]$FlutterInfo.Flutter
        frameworkRevision = [string]$FlutterInfo.FrameworkRevision
        engineRevision = [string]$FlutterInfo.EngineRevision
        dartVersion = [string]$FlutterInfo.Dart
        patchSetSha256 = $patchSetSha256
        dependencyLockSha256 = $dependencyLockSha256
        flutterSdkDirty = $flutterSdkDirty
        flutterSdkStatusSha256 = $flutterSdkStatusSha256
    } | ConvertTo-Json -Compress
    $fingerprint = Get-TextSha256 -Text $payload

    [pscustomobject]@{
        Flutter = [string]$FlutterInfo.Flutter
        Dart = [string]$FlutterInfo.Dart
        FrameworkRevision = [string]$FlutterInfo.FrameworkRevision
        EngineRevision = [string]$FlutterInfo.EngineRevision
        PatchSetSha256 = $patchSetSha256
        DependencyLockSha256 = $dependencyLockSha256
        FlutterSdkDirty = $flutterSdkDirty
        FlutterSdkStatusSha256 = $flutterSdkStatusSha256
        Fingerprint = $fingerprint
    }
}

function Get-NativeFingerprint {
    param(
        [Parameter(Mandatory = $true)][string]$BuildDir,
        [Parameter(Mandatory = $true)][string]$ProductVersion,
        [Parameter(Mandatory = $true)][string]$FlutterVersion
    )

    $root = (Resolve-Path -LiteralPath $BuildDir).Path
    $inputs = New-Object System.Collections.Generic.List[string]

    $windowsDir = Join-Path $root 'windows'
    if (Test-Path -LiteralPath $windowsDir) {
        Get-ChildItem -LiteralPath $windowsDir -Recurse -File |
            Where-Object {
                $_.FullName -notmatch '\\ephemeral\\' -and
                $_.FullName -notmatch '\\build\\'
            } |
            Sort-Object FullName |
            ForEach-Object {
                $rel = $_.FullName.Substring($root.Length + 1).Replace('\', '/')
                $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
                $inputs.Add("$rel|$hash")
            }
    }

    foreach ($leaf in @('pubspec.yaml', 'pubspec.lock')) {
        $path = Join-Path $root $leaf
        if (Test-Path -LiteralPath $path) {
            $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
            $inputs.Add("$leaf|$hash")
        }
    }

    # Include the actual resolved plugin locations, not only pubspec.lock.
    $packageConfig = Join-Path $root '.dart_tool\package_config.json'
    if (Test-Path -LiteralPath $packageConfig) {
        $inputs.Add("package_config|" + (Get-FileHash -LiteralPath $packageConfig -Algorithm SHA256).Hash)
        try {
            $pc = Get-Content -LiteralPath $packageConfig -Raw -Encoding UTF8 | ConvertFrom-Json
            $baseUri = [Uri]::new((Join-Path $root '.dart_tool') + '\')
            foreach ($pkg in $pc.packages) {
                $rootUri = [string]$pkg.rootUri
                if ([string]::IsNullOrWhiteSpace($rootUri)) { continue }
                try {
                    $pkgUri = [Uri]::new($baseUri, $rootUri)
                    $pkgRoot = [Uri]::UnescapeDataString($pkgUri.LocalPath)
                } catch {
                    $inputs.Add("plugin-resolve-error|$($pkg.name)|$rootUri")
                    continue
                }
                $pluginWindows = Join-Path $pkgRoot 'windows'
                if (-not (Test-Path -LiteralPath $pluginWindows)) { continue }

                $pkgName = [string]$pkg.name
                $pkgPubspec = Join-Path $pkgRoot 'pubspec.yaml'
                if (Test-Path -LiteralPath $pkgPubspec) {
                    $inputs.Add("plugin-pubspec|$pkgName|" + (Get-FileHash -LiteralPath $pkgPubspec -Algorithm SHA256).Hash)
                }
                Get-ChildItem -LiteralPath $pluginWindows -Recurse -File |
                    Where-Object { $_.FullName -notmatch '\\build\\' } |
                    Sort-Object FullName |
                    ForEach-Object {
                        $rel = $_.FullName.Substring($pkgRoot.Length + 1).Replace('\', '/')
                        $inputs.Add("plugin-native|$pkgName|$rel|" + (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)
                    }
            }
        } catch {
            $inputs.Add("package_config|unreadable")
        }
    } else {
        $inputs.Add("package_config|missing")
    }

    # Generated plugin registration/config files affect the native target.
    foreach ($rel in @(
        'windows\flutter\ephemeral\generated_plugin_registrant.cc',
        'windows\flutter\ephemeral\generated_plugins.cmake',
        'windows\flutter\ephemeral\generated_config.cmake',
        '.flutter-plugins-dependencies'
    )) {
        $path = Join-Path $root $rel
        if (Test-Path -LiteralPath $path) {
            $inputs.Add("generated-native|$rel|" + (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash)
        }
    }

    $cmakeCache = Join-Path $root 'build\windows\x64\CMakeCache.txt'
    if (Test-Path -LiteralPath $cmakeCache) {
        $hash = (Get-FileHash -LiteralPath $cmakeCache -Algorithm SHA256).Hash
        $inputs.Add("CMakeCache.txt|$hash")
    }

    $payload = @(
        "product=$ProductVersion",
        "flutter=$FlutterVersion"
    ) + $inputs
    $bytes = [Text.Encoding]::UTF8.GetBytes(($payload -join "`n"))
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $digest = $sha.ComputeHash($bytes)
        return (($digest | ForEach-Object { $_.ToString('x2') }) -join '')
    } finally {
        $sha.Dispose()
    }
}

function Get-CMakeGenerator {
    param([Parameter(Mandatory = $true)][string]$BuildDir)

    $cache = Join-Path $BuildDir 'build\windows\x64\CMakeCache.txt'
    if (Test-Path -LiteralPath $cache) {
        $line = Select-String -LiteralPath $cache -Pattern '^CMAKE_GENERATOR:INTERNAL=(.+)$' |
            Select-Object -First 1
        if ($line -and $line.Matches.Count -gt 0) {
            return $line.Matches[0].Groups[1].Value.Trim()
        }
    }
    return 'unknown'
}

function Enter-BuildLock {
    param([Parameter(Mandatory = $true)][string]$BuildDir)

    $lockDir = Join-Path $BuildDir '.build-cache'
    New-Item -ItemType Directory -Force -Path $lockDir | Out-Null
    $lockPath = Join-Path $lockDir 'build.lock'
    $token = [Guid]::NewGuid().ToString('N')
    $proc = Get-Process -Id $PID
    $payload = [ordered]@{
        pid = $PID
        started = $proc.StartTime.ToUniversalTime().ToString('o')
        buildDir = (Resolve-Path -LiteralPath $BuildDir).Path
        token = $token
    } | ConvertTo-Json -Compress

    for ($attempt = 0; $attempt -lt 2; $attempt++) {
        try {
            $stream = [IO.File]::Open(
                $lockPath,
                [IO.FileMode]::CreateNew,
                [IO.FileAccess]::ReadWrite,
                [IO.FileShare]::None
            )
            $bytes = [Text.Encoding]::UTF8.GetBytes($payload)
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush()
            return [pscustomobject]@{
                Path = $lockPath
                Stream = $stream
                Token = $token
                Pid = $PID
            }
        } catch [IO.IOException] {
            if (-not (Test-Path -LiteralPath $lockPath)) { continue }
            try {
                $existing = Get-Content -LiteralPath $lockPath -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
            } catch [IO.IOException] {
                throw "Another build is already running for $BuildDir (lock file is held): $lockPath"
            } catch {
                throw "Build lock exists and is unreadable: $lockPath. Remove it only after confirming no build is running."
            }
            $existingProcess = Get-Process -Id ([int]$existing.pid) -ErrorAction SilentlyContinue
            $sameProcess = $false
            if ($existingProcess) {
                $existingStarted = $existingProcess.StartTime.ToUniversalTime().ToString('o')
                $sameProcess = $existing.started -eq $existingStarted
            }
            if ($sameProcess) {
                throw "Another build is already running for $BuildDir (PID $($existing.pid))."
            }
            Remove-Item -LiteralPath $lockPath -Force
            continue
        }
    }

    throw "Unable to acquire build lock: $lockPath"
}

function Exit-BuildLock {
    param([Parameter(Mandatory = $true)]$Lock)

    if ($Lock.Stream) {
        $Lock.Stream.Dispose()
    }
    if (Test-Path -LiteralPath $Lock.Path) {
        try {
            $existing = Get-Content -LiteralPath $Lock.Path -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($existing.token -eq $Lock.Token) {
                Remove-Item -LiteralPath $Lock.Path -Force
            }
        } catch {
            # Never delete a lock that may belong to another process.
        }
    }
}

function Get-ReleaseArtifacts {
    param([Parameter(Mandatory = $true)][string]$ReleaseDir)

    Get-ChildItem -LiteralPath $ReleaseDir -Recurse -File |
        Where-Object { $_.Name -ne 'build-manifest.json' } |
        Sort-Object FullName |
        ForEach-Object {
            $rel = $_.FullName.Substring($ReleaseDir.Length + 1).Replace('\', '/')
            [pscustomobject]@{
                path = $rel
                size = $_.Length
                sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
            }
        }
}

function New-BuildManifest {
    param(
        [Parameter(Mandatory = $true)][string]$ReleaseDir,
        [Parameter(Mandatory = $true)]$Metadata,
        [string]$BuildId = '',
        [string]$FlutterVersion = '',
        [string]$DartVersion = '',
        [object]$Toolchain = $null,
        [string]$NativeFingerprint = '',
        [string]$CMakeGenerator = 'unknown',
        [string]$Architecture = 'x64'
    )

    if ([string]::IsNullOrWhiteSpace($BuildId)) {
        $BuildId = 'build-' + $Metadata.buildTime + '-' + $PID
    }
    $buildTimeUtc = [DateTimeOffset]::FromUnixTimeSeconds(
        [long]$Metadata.buildTime
    ).UtcDateTime.ToString('o')
    $toolchainPatchSet = ''
    $toolchainDependencyLock = ''
    $toolchainFingerprint = ''
    $frameworkRevision = ''
    $engineRevision = ''
    $flutterSdkDirty = 'unknown'
    $flutterSdkStatusSha256 = ''
    if ($null -ne $Toolchain) {
        $FlutterVersion = [string]$Toolchain.Flutter
        $DartVersion = [string]$Toolchain.Dart
        $frameworkRevision = [string]$Toolchain.FrameworkRevision
        $engineRevision = [string]$Toolchain.EngineRevision
        $toolchainPatchSet = [string]$Toolchain.PatchSetSha256
        $toolchainDependencyLock = [string]$Toolchain.DependencyLockSha256
        $toolchainFingerprint = [string]$Toolchain.Fingerprint
        $flutterSdkDirty = [string]$Toolchain.FlutterSdkDirty
        $flutterSdkStatusSha256 = [string]$Toolchain.FlutterSdkStatusSha256
    }

    [pscustomobject]@{
        schema = 2
        buildId = $BuildId
        identity = [pscustomobject]@{
            mode = $Metadata.mode
            versionName = $Metadata.versionName
            versionCode = [int]$Metadata.versionCode
            releaseTag = $Metadata.releaseTag
            buildTime = [int]$Metadata.buildTime
            commitHash = $Metadata.commitHash
            dirty = [bool]$Metadata.dirty
        }
        app = [pscustomobject]@{
            version = $Metadata.version.Marketing
            buildNumber = $Metadata.version.BuildNumber
            productVersion = $Metadata.version.ProductVersion
        }
        git = [pscustomobject]@{
            commit = $Metadata.commitHash
            dirty = [bool]$Metadata.dirty
        }
        toolchain = [pscustomobject]@{
            flutter = $FlutterVersion
            dart = $DartVersion
            frameworkRevision = $frameworkRevision
            engineRevision = $engineRevision
            patchSetSha256 = $toolchainPatchSet
            dependencyLockSha256 = $toolchainDependencyLock
            flutterSdkDirty = $flutterSdkDirty
            flutterSdkStatusSha256 = $flutterSdkStatusSha256
            fingerprint = $toolchainFingerprint
            cmakeGenerator = $CMakeGenerator
            architecture = $Architecture
            mode = $Metadata.mode
        }
        buildTime = $buildTimeUtc
        nativeFingerprint = $NativeFingerprint
        artifacts = @(Get-ReleaseArtifacts -ReleaseDir $ReleaseDir)
    }
}

function Write-BuildManifest {
    param(
        [Parameter(Mandatory = $true)]$Manifest,
        [Parameter(Mandatory = $true)][string]$Path
    )
    $Manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Assert-RequiredReleaseFiles {
    param([Parameter(Mandatory = $true)][string]$ReleaseDir)

    foreach ($rel in @('piliplus.exe', 'flutter_windows.dll', 'data\app.so')) {
        $path = Join-Path $ReleaseDir $rel
        if (-not (Test-Path -LiteralPath $path)) {
            throw "Required release file missing: $rel"
        }
    }
}

function Assert-ExeVersion {
    param(
        [Parameter(Mandatory = $true)][string]$ReleaseDir,
        [Parameter(Mandatory = $true)]$Version
    )

    $exe = Join-Path $ReleaseDir 'piliplus.exe'
    if (-not (Test-Path -LiteralPath $exe)) {
        throw "piliplus.exe missing: $exe"
    }
    $vi = (Get-Item -LiteralPath $exe).VersionInfo

    if ($vi.ProductVersion -ne $Version.ProductVersion) {
        throw "ProductVersion mismatch: actual='$($vi.ProductVersion)' expected='$($Version.ProductVersion)'"
    }
    if ($vi.FileVersion -ne $Version.ProductVersion) {
        throw "FileVersion mismatch: actual='$($vi.FileVersion)' expected='$($Version.ProductVersion)'"
    }
    if ($vi.FileMajorPart -ne $Version.Major -or
        $vi.FileMinorPart -ne $Version.Minor -or
        $vi.FileBuildPart -ne $Version.Patch -or
        $vi.FilePrivatePart -ne $Version.BuildNumber) {
        throw "FileVersion numeric mismatch: actual=$($vi.FileMajorPart).$($vi.FileMinorPart).$($vi.FileBuildPart).$($vi.FilePrivatePart) expected=$($Version.Major).$($Version.Minor).$($Version.Patch).$($Version.BuildNumber)"
    }
}

function Assert-FlutterGeneratedVersion {
    param(
        [Parameter(Mandatory = $true)][string]$BuildDir,
        [Parameter(Mandatory = $true)]$Version
    )

    $path = Join-Path $BuildDir 'windows\flutter\ephemeral\generated_config.cmake'
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Flutter generated config missing: $path"
    }
    $line = Select-String -LiteralPath $path -Pattern '^\s*set\(FLUTTER_VERSION\s+"([^"]+)"' |
        Select-Object -First 1
    if ($null -eq $line -or $line.Matches.Count -eq 0) {
        throw "FLUTTER_VERSION not found in $path"
    }
    $actual = $line.Matches[0].Groups[1].Value
    if ($actual -ne $Version.ProductVersion) {
        throw "Flutter generated version mismatch: actual='$actual' expected='$($Version.ProductVersion)' in $path"
    }
}

function Assert-BuildManifest {
    param(
        [Parameter(Mandatory = $true)][string]$ReleaseDir,
        [Parameter(Mandatory = $true)][string]$ManifestPath,
        [Parameter(Mandatory = $true)]$Version,
        [object]$Metadata = $null,
        [string[]]$AllowedExtraFiles = @()
    )

    if (-not (Test-Path -LiteralPath $ManifestPath)) {
        throw "build manifest missing: $ManifestPath"
    }
    $manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ([int]$manifest.schema -lt 2) {
        throw "Manifest schema $($manifest.schema) has no verifiable build identity; rebuild with the current scripts."
    }
    if ($null -eq $manifest.identity) {
        throw 'Manifest is missing identity block.'
    }
    if ($manifest.app.productVersion -ne $Version.ProductVersion) {
        throw "Manifest version mismatch: $($manifest.app.productVersion) != $($Version.ProductVersion)"
    }
    if ([string]$manifest.identity.versionName -ne [string]$manifest.app.version) {
        throw "Manifest identity.versionName mismatch: '$($manifest.identity.versionName)' != '$($manifest.app.version)'"
    }
    if ($null -ne $manifest.toolchain -and
        -not [string]::IsNullOrWhiteSpace([string]$manifest.toolchain.mode) -and
        [string]$manifest.toolchain.mode -ne [string]$manifest.identity.mode) {
        throw "Manifest toolchain.mode mismatch: '$($manifest.toolchain.mode)' != '$($manifest.identity.mode)'"
    }
    if ($null -eq $manifest.toolchain -or
        [string]::IsNullOrWhiteSpace([string]$manifest.toolchain.fingerprint)) {
        throw 'Manifest is missing toolchain.fingerprint.'
    }
    if ([string]::IsNullOrWhiteSpace([string]$manifest.toolchain.frameworkRevision) -or
        [string]::IsNullOrWhiteSpace([string]$manifest.toolchain.engineRevision)) {
        throw 'Manifest toolchain must record Flutter frameworkRevision and engineRevision.'
    }
    if ([int]$manifest.identity.versionCode -lt 1) {
        throw 'Manifest identity.versionCode must be >= 1.'
    }
    Assert-CommitHash -CommitHash ([string]$manifest.identity.commitHash) -Context 'Manifest identity.commitHash'
    Assert-BuildTime -BuildTime ([int]$manifest.identity.buildTime) -Context 'Manifest identity.buildTime'
    if ($manifest.identity.mode -notin @('Local', 'Official')) {
        throw "Manifest identity.mode is invalid: $($manifest.identity.mode)"
    }
    if ($manifest.identity.mode -eq 'Official') {
        Assert-OfficialReleaseTag `
            -Tag ([string]$manifest.identity.releaseTag) `
            -VersionName ([string]$manifest.identity.versionName) | Out-Null
        if ([bool]$manifest.identity.dirty) {
            throw 'Official manifest identity.dirty is true.'
        }
    } elseif (-not [string]::IsNullOrWhiteSpace([string]$manifest.identity.releaseTag)) {
        throw 'Local manifest identity.releaseTag must be empty.'
    }
    $expectedBuildTime = [DateTimeOffset]::FromUnixTimeSeconds(
        [long]$manifest.identity.buildTime
    ).UtcDateTime.ToString('o')
    if ([string]$manifest.buildTime -ne $expectedBuildTime) {
        throw "Manifest buildTime is inconsistent with identity.buildTime: '$($manifest.buildTime)' != '$expectedBuildTime'"
    }

    if ($null -ne $Metadata) {
        $manifestMetadata = [pscustomobject]@{
            mode = [string]$manifest.identity.mode
            versionName = [string]$manifest.identity.versionName
            versionCode = [int]$manifest.identity.versionCode
            releaseTag = [string]$manifest.identity.releaseTag
            buildTime = [int]$manifest.identity.buildTime
            commitHash = [string]$manifest.identity.commitHash
            dirty = ConvertTo-BuildBool -Value $manifest.identity.dirty -Context 'manifest identity.dirty'
        }
        Assert-BuildMetadataMatches -Expected $Metadata -Actual $manifestMetadata -Context 'Manifest identity'
    }

    $actual = @{}
    foreach ($artifact in (Get-ReleaseArtifacts -ReleaseDir $ReleaseDir)) {
        $actual[$artifact.path] = $artifact
    }
    $manifested = @{}
    foreach ($artifact in $manifest.artifacts) {
        $manifested[$artifact.path] = $true
        if (-not $actual.ContainsKey($artifact.path)) {
            throw "Manifest artifact missing: $($artifact.path)"
        }
        if ($actual[$artifact.path].size -ne $artifact.size) {
            throw "Size mismatch: $($artifact.path)"
        }
        if ($actual[$artifact.path].sha256 -ne $artifact.sha256) {
            throw "SHA256 mismatch: $($artifact.path)"
        }
    }

    $manifestFileName = [IO.Path]::GetFileName($ManifestPath)
    foreach ($path in $actual.Keys) {
        if ($path -eq 'build-manifest.json' -or $path -eq $manifestFileName) {
            continue
        }
        if ($AllowedExtraFiles -contains $path) {
            continue
        }
        if (-not $manifested.ContainsKey($path)) {
            throw "Unregistered file in release: $path"
        }
    }
    return $manifest
}
