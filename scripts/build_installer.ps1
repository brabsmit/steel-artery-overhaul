<#
.SYNOPSIS
  Compiles the standalone, single-file Windows GUI installer:
    dist\SteelArtery-Overhaul-Setup-v<ModVersion>.exe

  Embeds the verified overhaul payload (manifest.json, mod/ overlay,
  bundled LÖVE 11.5 runtime, README, CHANGELOG, and app icon) directly
  into the compiled .NET 4.x WinForms executable so players download
  ONE .exe and double-click to install — no .zip extraction or .bat needed.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\build_installer.ps1
#>
param(
    [string]$ModVersion = '2.1.0',
    [string]$GameVersion = '1.0.6'
)
$ErrorActionPreference = 'Stop'

$root       = Split-Path -Parent $PSScriptRoot
$contentDir = Join-Path $root 'dist\SteelArtery-Overhaul'
$csSource   = Join-Path $PSScriptRoot 'installer\SteelArterySetup.cs'
$iconPath   = Join-Path $root 'assets\overhaul.ico'
$bannerPath = Join-Path $root 'workshop\preview.jpg'
$exeOut     = Join-Path $root ("dist\SteelArtery-Overhaul-Setup-v$ModVersion.exe")

if (-not (Test-Path (Join-Path $contentDir 'manifest.json'))) {
    Write-Host "dist\SteelArtery-Overhaul missing — building base package first ..."
    & (Join-Path $PSScriptRoot 'package_mod.ps1') -ModVersion $ModVersion -GameVersion $GameVersion
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "package_mod.ps1 failed ($LASTEXITCODE)" }
}

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) {
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
if (-not (Test-Path $csc)) {
    throw "Windows .NET Framework 4.x compiler (csc.exe) not found."
}

# Stage lean payload zip (manifest, mod/, runtime/, README, CHANGELOG, icon — no .bat/.ps1 clutter)
$stageDir = Join-Path $env:TEMP ("sa-installer-stage-" + [guid]::NewGuid().ToString('N'))
$payloadZip = Join-Path $env:TEMP ("sa-installer-payload-" + [guid]::NewGuid().ToString('N') + '.zip')
try {
    New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
    Copy-Item -Force (Join-Path $contentDir 'manifest.json') (Join-Path $stageDir 'manifest.json')
    Copy-Item -Recurse -Force (Join-Path $contentDir 'mod') (Join-Path $stageDir 'mod')
    if (Test-Path (Join-Path $contentDir 'runtime')) {
        Copy-Item -Recurse -Force (Join-Path $contentDir 'runtime') (Join-Path $stageDir 'runtime')
    }
    if (Test-Path (Join-Path $contentDir 'README.txt')) {
        Copy-Item -Force (Join-Path $contentDir 'README.txt') (Join-Path $stageDir 'README.txt')
    }
    $clPath = Join-Path $root 'CHANGELOG.md'
    if (Test-Path $clPath) {
        Copy-Item -Force $clPath (Join-Path $stageDir 'CHANGELOG.txt')
    }
    if (Test-Path $iconPath) {
        Copy-Item -Force $iconPath (Join-Path $stageDir 'overhaul.ico')
    }

    # Build payload zip using .NET ZipFile with forward-slash entries for clean lookup
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $payloadZip, [System.IO.Compression.CompressionLevel]::Optimal, $false)

    $fwDir = Split-Path $csc
    $cscArgs = @(
        '/nologo',
        '/optimize+',
        '/target:winexe',
        '/platform:anycpu',
        "/out:$exeOut",
        "/resource:$payloadZip,SteelArtery.payload.zip",
        "/r:$(Join-Path $fwDir 'System.Windows.Forms.dll')",
        "/r:$(Join-Path $fwDir 'System.Drawing.dll')",
        "/r:$(Join-Path $fwDir 'System.IO.Compression.dll')",
        "/r:$(Join-Path $fwDir 'System.IO.Compression.FileSystem.dll')",
        "/r:$(Join-Path $fwDir 'System.Web.Extensions.dll')"
    )
    if (Test-Path $iconPath) {
        $cscArgs += "/win32icon:$iconPath"
    }
    if (Test-Path $bannerPath) {
        $cscArgs += "/resource:$bannerPath,SteelArtery.banner.jpg"
    }
    $cscArgs += $csSource

    Write-Host "Compiling standalone Windows GUI installer ..." -ForegroundColor Cyan
    $out = & $csc @cscArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        $out | ForEach-Object { Write-Host $_ -ForegroundColor Red }
        throw "csc.exe compilation failed (exit $LASTEXITCODE)"
    }
    $sizeMb = [math]::Round(((Get-Item $exeOut).Length / 1MB), 2)
    Write-Host "Standalone installer built: $exeOut ($sizeMb MB)" -ForegroundColor Green
} finally {
    Remove-Item -Recurse -Force $stageDir -ErrorAction SilentlyContinue
    Remove-Item -Force $payloadZip -ErrorAction SilentlyContinue
}
exit 0
