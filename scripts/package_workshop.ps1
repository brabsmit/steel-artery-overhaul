<#
.SYNOPSIS
  Builds the release upload bundle, ready-to-run SteamCMD VDF,
  standalone Windows GUI Setup EXE, and companion release ZIP archive for Steel Artery: Grand Rail-Empire Overhaul.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\package_workshop.ps1
#>
param(
    [string]$ModVersion = '2.3.0',
    [string]$GameVersion = '1.0.6',
    [string]$PublishedFileId = '',
    [string]$Visibility = '2'
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$pkgScript = Join-Path $PSScriptRoot 'package_mod.ps1'
$contentDir = Join-Path $root 'dist\SteelArtery-Overhaul'
$previewFile = Join-Path $root 'workshop\preview.jpg'
$descFile = Join-Path $root 'workshop\STEAM_DESCRIPTION.bbcode'
$templateVdf = Join-Path $root 'workshop\workshop_item.vdf'
$changelogSrc = Join-Path $root 'CHANGELOG.md'
$vdfOut = Join-Path $root 'dist\workshop_upload.vdf'
$zipOut = Join-Path $root ("dist\SteelArtery-Overhaul-v$ModVersion.zip")
$setupOut = Join-Path $root ("dist\SteelArtery-Overhaul-Setup-v$ModVersion.exe")
$sumsOut = Join-Path $root 'dist\SHA256SUMS.txt'

if (-not $PublishedFileId) {
    $PublishedFileId = '0'
    if (Test-Path $templateVdf) {
        $m = [regex]::Match((Get-Content -Raw $templateVdf), '"publishedfileid"\s+"(\d+)"')
        if ($m.Success) { $PublishedFileId = $m.Groups[1].Value }
    }
}

# 1. Build base mod package
& $pkgScript -ModVersion $ModVersion -GameVersion $GameVersion
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "package_mod.ps1 failed with exit code $LASTEXITCODE" }
if (Test-Path $changelogSrc) {
    Copy-Item -Force $changelogSrc (Join-Path $contentDir 'CHANGELOG.txt')
}

# 2. Verify preview artwork (< 1 MB Steam Workshop limit)
if (-not (Test-Path $previewFile)) {
    throw "Missing Workshop preview image: $previewFile"
}
$previewBytes = (Get-Item $previewFile).Length
if ($previewBytes -gt 1048576) {
    throw "Preview image exceeds Steam Workshop 1 MB limit ($previewBytes bytes): $previewFile"
}

# 3. Emit ready-to-upload SteamCMD VDF (real newlines; defaults to Private visibility=2)
$descRaw = if (Test-Path $descFile) {
    (((Get-Content -Raw -Encoding UTF8 $descFile) -replace '\\', '\\') -replace '"', "'").Trim()
} else {
    "Steel Artery: Grand Rail-Empire Overhaul v$ModVersion for game v$GameVersion."
}
$vdfContent = @"
"workshopitem"
{
	"appid"		"3602030"
	"publishedfileid"		"$PublishedFileId"
	"contentfolder"		"$($contentDir -replace '\\', '\\')"
	"previewfile"		"$($previewFile -replace '\\', '\\')"
	"visibility"		"$Visibility"
	"title"		"Steel Artery: Grand Rail-Empire Overhaul (v$ModVersion)"
	"description"		"$descRaw"
	"changenote"		"v$ModVersion — 17-phase overhaul: 25 new/revived buildings, 19 research lines, Grand Endgame Wonder/Prestige/Crises, 4-Season climate, Dynamic Markets, Carriage Districts, Citizen Veterancy & Traits, 3 Political Factions, Imperial Standing & Favors, Depot Tier I-III upgrades, Founding Charters, Emergency Protocols, Live Top-Bar Telemetry, 18 Journey Events."
}
"@
[System.IO.File]::WriteAllText($vdfOut, $vdfContent, (New-Object System.Text.UTF8Encoding($false)))

# 4. Build standalone release ZIP for portable/manual installs (POSIX forward-slash entries)
if (Test-Path $zipOut) { Remove-Item -Force $zipOut }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zipStream = [System.IO.File]::Open($zipOut, [System.IO.FileMode]::Create)
try {
    $archive = New-Object System.IO.Compression.ZipArchive($zipStream, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $baseParent = Split-Path -Parent $contentDir
        foreach ($f in (Get-ChildItem -LiteralPath $contentDir -Recurse -File)) {
            $relEntry = ($f.FullName.Substring($baseParent.Length).TrimStart('\', '/')) -replace '\\', '/'
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $f.FullName, $relEntry, [System.IO.Compression.CompressionLevel]::Optimal)
        }
    } finally {
        $archive.Dispose()
    }
} finally {
    $zipStream.Dispose()
}

# 5. Compile standalone single-file Windows GUI installer (.exe)
$installerScript = Join-Path $PSScriptRoot 'build_installer.ps1'
if (Test-Path $installerScript) {
    & $installerScript -ModVersion $ModVersion -GameVersion $GameVersion
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "build_installer.ps1 failed with exit code $LASTEXITCODE" }
}

# 6. Emit SHA-256 release checksums for verification
$sumLines = @()
foreach ($artifact in @($setupOut, $zipOut, (Join-Path $contentDir 'manifest.json'), $previewFile)) {
    if (Test-Path $artifact) {
        $h = (Get-FileHash -Path $artifact -Algorithm SHA256).Hash.ToLowerInvariant()
        $rel = ($artifact.Substring($root.Length).TrimStart('\', '/')) -replace '\\', '/'
        $sumLines += "$h  $rel"
    }
}
[System.IO.File]::WriteAllText($sumsOut, ($sumLines -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))

$contentMb = [math]::Round(((Get-ChildItem -Recurse -File $contentDir | Measure-Object Length -Sum).Sum / 1MB), 2)
$zipMb = [math]::Round(((Get-Item $zipOut).Length / 1MB), 2)
$setupMb = if (Test-Path $setupOut) { [math]::Round(((Get-Item $setupOut).Length / 1MB), 2) } else { 0 }
$previewKb = [math]::Round(($previewBytes / 1KB), 1)

Write-Host ""
Write-Host "Workshop package ready!"
Write-Host "  Content folder : $contentDir ($contentMb MB)"
Write-Host "  Preview image  : $previewFile ($previewKb KB)"
Write-Host "  SteamCMD VDF   : $vdfOut"
Write-Host "  Setup EXE      : $setupOut ($setupMb MB)"
Write-Host "  Release ZIP    : $zipOut ($zipMb MB)"
Write-Host "  SHA-256 sums   : $sumsOut"
Write-Host "Upload command:"
Write-Host "  steamcmd +login <steam_user> +workshop_build_item `"$vdfOut`" +quit"
