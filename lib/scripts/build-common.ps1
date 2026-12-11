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
        Raw = $raw.Trim()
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
        [Parameter(Mandatory = $true)]$Version,
        [Parameter(Mandatory = $true)][string]$BuildId,
        [string]$GitCommit = 'LOCAL-TEST',
        [string]$FlutterVersion = '',
        [string]$DartVersion = '',
        [string]$NativeFingerprint = '',
        [string]$CMakeGenerator = 'unknown',
        [string]$BuildMode = 'release',
        [string]$Architecture = 'x64'
    )

    [pscustomobject]@{
        schema = 1
        buildId = $BuildId
        app = [pscustomobject]@{
            version = $Version.Marketing
            buildNumber = $Version.BuildNumber
            productVersion = $Version.ProductVersion
        }
        git = [pscustomobject]@{
            commit = $GitCommit
            dirty = $false
        }
        toolchain = [pscustomobject]@{
            flutter = $FlutterVersion
            dart = $DartVersion
            cmakeGenerator = $CMakeGenerator
            architecture = $Architecture
            mode = $BuildMode
        }
        buildTime = (Get-Date).ToString('o')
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

function Assert-BuildManifest {
    param(
        [Parameter(Mandatory = $true)][string]$ReleaseDir,
        [Parameter(Mandatory = $true)][string]$ManifestPath,
        [Parameter(Mandatory = $true)]$Version,
        [string[]]$AllowedExtraFiles = @()
    )

    if (-not (Test-Path -LiteralPath $ManifestPath)) {
        throw "build manifest missing: $ManifestPath"
    }
    $manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.app.productVersion -ne $Version.ProductVersion) {
        throw "Manifest version mismatch: $($manifest.app.productVersion) != $($Version.ProductVersion)"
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
