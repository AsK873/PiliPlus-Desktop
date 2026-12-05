param(
    [string]$Arg = ''
)

try {
    $versionName = $null

    $versionCode = [int](git rev-list --count HEAD).Trim()

    $commitHash = (git rev-parse HEAD).Trim()

    foreach ($line in (Get-Content -Path 'pubspec.yaml' -Encoding UTF8)) {
        if ($line -match '^\s*version:\s*([\d\.]+)') {
            $versionName = $matches[1]
            break
        }
    }

    if ($null -eq $versionName) {
        throw 'version not found'
    }

    $buildTime = [int]([DateTimeOffset]::Now.ToUnixTimeSeconds())

    $releaseTag = $env:PILI_TAG
    if ($null -eq $releaseTag) {
        $releaseTag = ''
    }

    $data = @{
        'pili.name' = $versionName
        'pili.code' = $versionCode
        'pili.hash' = $commitHash
        'pili.time' = $buildTime
        'pili.tag' = $releaseTag
    }

    $data | ConvertTo-Json -Compress | Out-File 'pili_release.json' -Encoding UTF8

    Add-Content -Path $env:GITHUB_ENV -Value "version=$versionName"
    Add-Content -Path $env:GITHUB_ENV -Value "build_code=$versionCode"
}
catch {
    Write-Error "Prebuild Error: $($_.Exception.Message)"
    exit 1
}