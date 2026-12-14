param(
    [string]$Version = '',
    [string]$Tag = '',
    [int]$Code = 0,
    [string]$Hash = '',
    [int]$Time = 0,
    [string]$SourceRoot = '',
    [object]$Dirty = $null,
    [string]$OutputPath = 'pili_release.local.json'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'build-common.ps1')

# Legacy entry point; it no longer writes fixed LOCAL-TEST / empty-tag fake metadata.
# For an Official build use build.ps1 or build-windows-release.ps1 -BuildMode Official.
if (Test-Path -LiteralPath $OutputPath) {
    throw "Output already exists: $OutputPath. Choose another -OutputPath; this script never overwrites."
}
if (-not [string]::IsNullOrWhiteSpace($Tag)) {
    throw 'Local metadata must not carry a Release tag. Use build.ps1 or build-windows-release.ps1 -BuildMode Official -Tag <tag>.'
}

$root = if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
    (Get-Location).Path
} else {
    (Resolve-Path -LiteralPath $SourceRoot).Path
}
$productVersion = if ([string]::IsNullOrWhiteSpace($Version)) {
    (Get-PubspecVersionInfo -PubspecPath (Join-Path $root 'pubspec.yaml')).ProductVersion
} else {
    (Get-VersionInfoFromString -Version $Version).ProductVersion
}

$metadata = New-BuildMetadata `
    -BuildMode Local `
    -VersionName $productVersion `
    -VersionCode $Code `
    -BuildTime $Time `
    -CommitHash $Hash `
    -SourceRoot $root `
    -BuildDir $root `
    -Dirty $Dirty
Write-BuildMetadataFile -Metadata $metadata -Path $OutputPath

Write-Host "LOCAL TEST BUILD metadata: $OutputPath"
Write-Host "  pili.name=$($metadata.versionName) pili.code=$($metadata.versionCode) pili.hash=$($metadata.commitHash) pili.time=$($metadata.buildTime) pili.mode=$($metadata.mode) pili.dirty=$($metadata.dirty)"
Write-Host '  pili.tag='
