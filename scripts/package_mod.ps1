<#
.SYNOPSIS
  Builds the distributable Steel Artery Overhaul mod package from this
  repository into dist\SteelArtery-Overhaul\.

  The package contains only the overlay diff between the editable
  game/ tree and the pristine extracted/ baseline (files that differ
  or are new), the install/uninstall scripts, a README, a manifest
  with SHA-256 hashes, and (when tools\love-11.5-win64 is present)
  a bundled LÖVE runtime. The installer falls back to downloading
  LÖVE if no runtime is bundled.

  Requires extracted/ (pristine baseline) and game/ (editable tree).
  The base .exe hash is recorded from -ExePath or the first Steam
  install found; without it the installer skips the version check.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\package_mod.ps1

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\package_mod.ps1 -ModVersion 1.1.0 -ExePath "C:\Program Files (x86)\Steam\steamapps\common\Steel Artery Train City Builder\Steel Artery Train City Builder.exe"
#>
param(
    [string]$ModVersion = '2.0.0',
    [string]$GameVersion = '1.0.6',
    [string]$LoveVersion = '11.5',
    [string]$Dest = '',
    [string]$ExePath = ''
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$src  = Join-Path $root 'extracted'
$lua  = Join-Path $root 'game'
if (-not (Test-Path $src)) { throw "Missing pristine baseline: $src" }
if (-not (Test-Path $lua)) { throw "Missing Lua tree: $lua" }
if (-not $Dest) { $Dest = Join-Path $root 'dist\SteelArtery-Overhaul' }

if (Test-Path $Dest) { Remove-Item -Recurse -Force $Dest }
New-Item -ItemType Directory -Force -Path (Join-Path $Dest 'mod') | Out-Null

# ------------------------------------------------------------- diff overlay
$manifestFiles = @()
$count = 0
foreach ($file in Get-ChildItem -Path $lua -Recurse -File | Sort-Object FullName) {
    if ($file.Name -eq '.gitignore') { continue }
    $relative = $file.FullName.Substring($lua.Length).TrimStart('\', '/')
    $baseline = Join-Path $src $relative
    $changed = $true
    if (Test-Path $baseline) {
        $hashNew = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash
        $hashOld = (Get-FileHash -Path $baseline -Algorithm SHA256).Hash
        if ($hashNew -eq $hashOld) { $changed = $false }
    }
    if ($changed) {
        $target = Join-Path $Dest ("mod\" + $relative)
        New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
        Copy-Item -Force $file.FullName $target
        $manifestFiles += [ordered]@{
            path   = $relative
            sha256 = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $count++
    }
}
Write-Host "Overlay: $count changed/new files."

# --------------------------------------------------------------- base hash
$baseHash = $null
$exe = $ExePath
if (-not $exe) {
    foreach ($candidate in @(
            (Join-Path ${env:ProgramFiles(x86)} 'Steam\steamapps\common\Steel Artery Train City Builder\Steel Artery Train City Builder.exe'),
            (Join-Path $env:ProgramFiles 'Steam\steamapps\common\Steel Artery Train City Builder\Steel Artery Train City Builder.exe'))) {
        if (Test-Path $candidate) { $exe = $candidate; break }
    }
}
if ($exe -and (Test-Path $exe)) {
    $baseHash = (Get-FileHash -Path $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Host "Base exe hash recorded from: $exe"
} else {
    Write-Warning 'Base .exe not found; manifest will have no base_exe_sha256 and the installer will skip the version check. Re-run with -ExePath.'
}

# --------------------------------------------------------------- runtime
$runtimeSource = Join-Path $root "tools\love-$LoveVersion-win64"
if (Test-Path (Join-Path $runtimeSource 'love.exe')) {
    Write-Host 'Bundling LÖVE runtime ...'
    Copy-Item -Recurse -Force $runtimeSource (Join-Path $Dest "runtime\love-$LoveVersion-win64")
} else {
    Write-Warning "tools\love-$LoveVersion-win64 not found; the installer will download LÖVE $LoveVersion instead."
}

# ------------------------------------------------------------------ scripts
Copy-Item -Force (Join-Path $PSScriptRoot 'install_overhaul.ps1') (Join-Path $Dest 'install_overhaul.ps1')
Copy-Item -Force (Join-Path $PSScriptRoot 'uninstall_overhaul.ps1') (Join-Path $Dest 'uninstall_overhaul.ps1')
@(
    '@echo off',
    'REM Steel Artery - Overhaul installer. Pass args through, e.g. -Dest "D:\Games\Steel Artery - Overhaul" -Force -Verify',
    'powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_overhaul.ps1" %*',
    'if "%~1"=="" pause',
    'if errorlevel 1 if not "%~1"=="" pause'
) | Set-Content -Path (Join-Path $Dest 'Install Overhaul.bat') -Encoding ASCII
@(
    '@echo off',
    'REM Steel Artery - Overhaul uninstaller. Only removes the overhaul folder.',
    'powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall_overhaul.ps1" %*',
    'if errorlevel 1 pause'
) | Set-Content -Path (Join-Path $Dest 'Uninstall Overhaul.bat') -Encoding ASCII

$readmeSource = Join-Path $PSScriptRoot 'mod_readme.txt'
if (Test-Path $readmeSource) {
    $readme = (Get-Content -Raw -Encoding UTF8 $readmeSource) -replace '@MOD_VERSION@', $ModVersion -replace '@GAME_VERSION@', $GameVersion
    [System.IO.File]::WriteAllText(
        (Join-Path $Dest 'README.txt'),
        $readme,
        (New-Object System.Text.UTF8Encoding($false)))
}

# ----------------------------------------------------------------- manifest
$manifest = [ordered]@{
    mod_version       = $ModVersion
    game_version      = $GameVersion
    love_version      = $LoveVersion
    base_exe_sha256   = $baseHash
    built             = (Get-Date).ToString('yyyy-MM-dd')
    files             = $manifestFiles
}
# Write BOM-free: PowerShell 5.1's -Encoding UTF8 emits a BOM that
# strict JSON parsers (and the installer's verification step on
# other runtimes) reject.
[System.IO.File]::WriteAllText(
    (Join-Path $Dest 'manifest.json'),
    ($manifest | ConvertTo-Json -Depth 4),
    (New-Object System.Text.UTF8Encoding($false)))

Write-Host "Package built: $Dest" -ForegroundColor Green
Write-Host 'Install with: powershell -ExecutionPolicy Bypass -File install_overhaul.ps1  (or double-click Install Overhaul.bat)'
