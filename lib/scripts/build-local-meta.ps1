param(
    [string]$Version = '',
    [string]$Tag = '',
    [int]$Code = 1,
    [string]$Hash = 'LOCAL-TEST',
    [int]$Time = 0,
    [string]$OutputPath = 'pili_release.local.json'
)

$ErrorActionPreference = 'Stop'

# 本地 Release 测试用元数据生成器。
# 不调用 Git、不修改 pubspec.yaml、不覆盖已有文件。
if (Test-Path $OutputPath) {
    throw "Output already exists: $OutputPath. Choose another -OutputPath; this script never overwrites."
}

$versionName = $Version.Trim()
if ([string]::IsNullOrWhiteSpace($versionName)) {
    $pubspec = Get-Content -Path 'pubspec.yaml' -Raw -Encoding UTF8
    $match = [regex]::Match($pubspec, '(?m)^version:\s*([\d\.]+)')
    if (-not $match.Success) {
        throw 'version not found in pubspec.yaml'
    }
    $versionName = $match.Groups[1].Value
}

$buildTime = if ($Time -gt 0) {
    $Time
}
else {
    [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
}

$data = [ordered]@{
    'pili.name' = $versionName
    'pili.code' = $Code
    'pili.hash' = $Hash
    'pili.time' = $buildTime
    'pili.tag' = $Tag
}

$data | ConvertTo-Json -Compress | Set-Content -Path $OutputPath -Encoding utf8

Write-Host "LOCAL TEST BUILD metadata: $OutputPath"
Write-Host "  pili.name=$versionName pili.code=$Code pili.hash=$Hash pili.time=$buildTime"
Write-Host "  pili.tag=$Tag"
if ([string]::IsNullOrEmpty($Tag)) {
    Write-Host '  WARNING: empty tag -> Windows automatic update check will be skipped.'
}
