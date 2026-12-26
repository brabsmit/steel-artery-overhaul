<#
.SYNOPSIS
  Installs the Steel Artery Overhaul mod next to (never inside) a Steam
  installation of Steel Artery: Train City Builder.

  The mod is a set of patched game files shipped as an overlay. This
  script finds the Steam install, extracts the embedded .love archive
  from the fused .exe, applies the overlay into a fresh folder, drops
  in a standalone LÖVE 11.5 runtime, and writes a launcher .bat.
  The original Steam installation is never modified; uninstalling is
  deleting the installed folder.

.EXAMPLE
  .\install_overhaul.ps1
  Installs to %LOCALAPPDATA%\Steel Artery - Overhaul using the first
  Steam library found.

.EXAMPLE
  .\install_overhaul.ps1 -SteamPath "D:\Steam\steamapps\common\Steel Artery Train City Builder" -Dest "D:\Games\Steel Artery - Overhaul" -Force

.EXAMPLE
  .\install_overhaul.ps1 -Verify
  Also runs the installed copy's built-in smoke probe and reports the
  result.
#>
param(
    [string]$SteamPath = '',
    [string]$Dest = '',
    [string]$ExePath = '',
    [switch]$Force,
    [switch]$IgnoreBaseHash,
    [switch]$Verify
)
$ErrorActionPreference = 'Stop'

$ModRoot = $PSScriptRoot
$DefaultDest = Join-Path $env:LOCALAPPDATA 'Steel Artery - Overhaul'
if (-not $Dest) { $Dest = $DefaultDest }

function Fail {
    param([string]$Message)
    Write-Host "ERROR: $Message" -ForegroundColor Red
    exit 1
}

function Find-SteelArteryExe {
    param([string]$InstallDir)
    $exact = Join-Path $InstallDir 'Steel Artery Train City Builder.exe'
    if (Test-Path $exact) { return $exact }
    $candidates = Get-ChildItem -Path $InstallDir -Filter '*.exe' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Length -gt 10MB } | Sort-Object Length -Descending
    if ($candidates) { return $candidates[0].FullName }
    return $null
}

function Find-SteamInstall {
    param([string]$Hint)
    if ($Hint) {
        $exe = Find-SteelArteryExe -InstallDir $Hint
        if ($exe) { return @{ Dir = $Hint; Exe = $exe } }
        Fail "No Steel Artery .exe found under -SteamPath '$Hint'."
    }

    $roots = @()
    # Check Windows registry for custom Steam installation path first.
    foreach ($regPath in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam')) {
        try {
            $sp = (Get-ItemProperty -Path $regPath -Name 'SteamPath' -ErrorAction SilentlyContinue).SteamPath
            if (-not $sp) { $sp = (Get-ItemProperty -Path $regPath -Name 'InstallPath' -ErrorAction SilentlyContinue).InstallPath }
            if ($sp) {
                $sp = $sp -replace '/', '\'
                if ((Test-Path $sp -PathType Container) -and ($sp -notin $roots)) { $roots += $sp }
            }
        } catch {}
    }
    foreach ($candidate in @(
            (Join-Path ${env:ProgramFiles(x86)} 'Steam'),
            (Join-Path $env:ProgramFiles 'Steam'),
            'C:\Steam', 'D:\Steam', 'E:\Steam')) {
        if ((Test-Path $candidate -PathType Container) -and ($candidate -notin $roots)) {
            $roots += $candidate
        }
    }
    # Library folders from libraryfolders.vdf (multi-drive Steam installs).
    foreach ($root in @($roots)) {
        $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($match in [regex]::Matches((Get-Content -Raw $vdf), '"path"\s+"([^"]+)"')) {
                $extra = $match.Groups[1].Value -replace '\\\\', '\'
                if ((Test-Path $extra -PathType Container) -and ($extra -notin $roots)) {
                    $roots += $extra
                }
            }
        }
    }
    foreach ($root in $roots) {
        $install = Join-Path $root 'steamapps\common\Steel Artery Train City Builder'
        $exe = Find-SteelArteryExe -InstallDir $install
        if ($exe) { return @{ Dir = $install; Exe = $exe } }
    }
    Fail 'Steam install of Steel Artery not found. Re-run with -SteamPath pointing at steamapps\common\Steel Artery Train City Builder.'
}

# ---------------------------------------------------------------- manifest
$manifestPath = Join-Path $ModRoot 'manifest.json'
if (-not (Test-Path $manifestPath)) { Fail "manifest.json missing next to installer ($manifestPath). The mod package is incomplete." }
$manifest = Get-Content -Raw $manifestPath | ConvertFrom-Json
$loveVersion = if ($manifest.love_version) { $manifest.love_version } else { '11.5' }

# ------------------------------------------------------------------- locate
if ($ExePath) {
    if (-not (Test-Path $ExePath)) { Fail "Base .exe not found: $ExePath" }
    $install = @{ Dir = (Split-Path $ExePath); Exe = $ExePath }
} else {
    $install = Find-SteamInstall -Hint $SteamPath
}
Write-Host "Base game: $($install.Exe)"

if ($manifest.base_exe_sha256 -and -not $IgnoreBaseHash) {
    $actualHash = (Get-FileHash -Path $install.Exe -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $manifest.base_exe_sha256.ToLowerInvariant()) {
        Fail ("Base .exe hash mismatch (expected $($manifest.base_exe_sha256), got $actualHash). " +
              'The game may have been updated; this mod was built for Steel Artery ' +
              "$($manifest.game_version). Use -IgnoreBaseHash to install anyway.")
    }
    Write-Host 'Base game version verified by hash.'
}

# ----------------------------------------------------------------- dest prep
$fullDest = [System.IO.Path]::GetFullPath($Dest).TrimEnd('\', '/')
$fullSteam = [System.IO.Path]::GetFullPath($install.Dir).TrimEnd('\', '/')
if ($fullDest.Length -le 3 -or $fullDest -eq ([System.IO.Path]::GetPathRoot($fullDest)).TrimEnd('\', '/')) {
    Fail "Refusing to install into drive root: '$Dest'."
}
if ($fullDest -ieq $fullSteam -or $fullDest.StartsWith($fullSteam + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    Fail "Refusing to install inside the original Steam installation folder: '$Dest'."
}
if (Test-Path $Dest) {
    $hasMarker = (Test-Path (Join-Path $Dest '.steel_artery_overhaul')) -or (Test-Path (Join-Path $Dest 'OVERHAUL_README.txt'))
    $isEmpty = -not (Get-ChildItem -Path $Dest -Force -ErrorAction SilentlyContinue | Select-Object -First 1)
    if (-not $hasMarker -and -not $isEmpty) {
        Fail "Refusing to delete non-empty folder '$Dest' because it does not look like a prior Steel Artery Overhaul install (missing OVERHAUL_README.txt marker). Pick a dedicated folder."
    }
    if (-not $Force) {
        $answer = Read-Host "Destination '$Dest' already exists. Replace it? [y/N]"
        if ($answer -notmatch '^[yY]') { Write-Host 'Aborted.'; exit 0 }
    }
    Write-Host "Removing existing destination: $Dest"
    Remove-Item -Recurse -Force $Dest
}
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
# Write ownership marker immediately so an interrupted install can always be retried cleanly.
"Steel Artery Overhaul $($manifest.mod_version)" | Set-Content -Path (Join-Path $Dest '.steel_artery_overhaul') -Encoding ASCII

# ------------------------------------------------------------ extract .love
# Expand-Archive only accepts .zip, so the extracted archive is
# staged with a .zip extension (identical bytes).
$tempLove = Join-Path $env:TEMP ("steel-artery-overhaul-{0}.zip" -f ([guid]::NewGuid().ToString('N')))
$looseLove = Get-ChildItem -Path $install.Dir -Filter '*.love' -File -ErrorAction SilentlyContinue | Select-Object -First 1
if ($looseLove) {
    Write-Host "Using loose .love archive: $($looseLove.FullName)"
    Copy-Item $looseLove.FullName $tempLove -Force
} else {
    Write-Host 'Extracting embedded .love archive from fused .exe ...'
    # Find the first PK\x03\x04 signature with a chunked Latin-1 scan
    # (string.IndexOf is native-speed; 8 MB windows keep memory bounded).
    $latin1 = [System.Text.Encoding]::GetEncoding('ISO-8859-1')
    $pattern = -join (@(0x50, 0x4B, 0x03, 0x04) | ForEach-Object { [char]$_ })
    $fs = [System.IO.File]::OpenRead($install.Exe)
    $offset = -1
    try {
        $chunkSize = 8MB
        $buffer = New-Object byte[] ($chunkSize + 3)
        $carry = New-Object byte[] 0
        $consumed = 0
        while (($read = $fs.Read($buffer, 0, $chunkSize)) -gt 0) {
            $window = New-Object byte[] ($carry.Length + $read)
            if ($carry.Length -gt 0) { [Array]::Copy($carry, 0, $window, 0, $carry.Length) }
            [Array]::Copy($buffer, 0, $window, $carry.Length, $read)
            $idx = $latin1.GetString($window).IndexOf($pattern)
            if ($idx -ge 0) { $offset = ($consumed - $carry.Length) + $idx; break }
            if ($window.Length -ge 3) {
                $carry = New-Object byte[] 3
                [Array]::Copy($window, $window.Length - 3, $carry, 0, 3)
            }
            $consumed += $read
        }
    } finally { $fs.Dispose() }
    if ($offset -lt 0) { Fail 'Embedded .love archive not found in the base .exe.' }
    Write-Host "  Archive found at byte offset $offset."
    $in = [System.IO.File]::OpenRead($install.Exe)
    $out = [System.IO.File]::Create($tempLove)
    try {
        $in.Seek($offset, [System.IO.SeekOrigin]::Begin) | Out-Null
        $in.CopyTo($out)
    } finally { $out.Dispose(); $in.Dispose() }
}
Expand-Archive -Path $tempLove -DestinationPath $Dest -Force
Remove-Item $tempLove -Force -ErrorAction SilentlyContinue
if (-not (Test-Path (Join-Path $Dest 'main.lua'))) { Fail 'Extraction finished but main.lua is missing from the destination.' }
Write-Host "Base game extracted to: $Dest"

# --------------------------------------------------------------- apply mod
$modDir = Join-Path $ModRoot 'mod'
if (-not (Test-Path $modDir)) { Fail "Mod overlay folder missing: $modDir" }
$modFiles = Get-ChildItem -Path $modDir -Recurse -File
Write-Host "Applying overhaul overlay ($($modFiles.Count) files) ..."
foreach ($file in $modFiles) {
    $relative = $file.FullName.Substring($modDir.Length).TrimStart('\', '/')
    $target = Join-Path $Dest $relative
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Copy-Item -Force $file.FullName $target
}
if ($manifest.files) {
    $bad = 0
    foreach ($entry in $manifest.files) {
        $target = Join-Path $Dest $entry.path
        if (-not (Test-Path $target)) { $bad++; Write-Host "  MISSING after overlay: $($entry.path)" -ForegroundColor Red; continue }
        $hash = (Get-FileHash -Path $target -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -ne $entry.sha256.ToLowerInvariant()) { $bad++; Write-Host "  HASH MISMATCH: $($entry.path)" -ForegroundColor Red }
    }
    if ($bad -gt 0) { Fail "$bad overlaid file(s) failed manifest verification." }
    Write-Host "Overlay verified against manifest ($($manifest.files.Count) files)."
}

# -------------------------------------------------------------- LOVE runtime
$runtimeDest = Join-Path $Dest 'runtime'
$bundledLove = Join-Path $ModRoot "runtime\love-$loveVersion-win64\love.exe"
if (Test-Path $bundledLove) {
    Write-Host 'Installing bundled LOVE runtime ...'
    Copy-Item -Recurse -Force (Join-Path $ModRoot "runtime\love-$loveVersion-win64") $runtimeDest
} else {
    $zipUrl = "https://github.com/love2d/love/releases/download/$loveVersion/love-$loveVersion-win64.zip"
    Write-Host "Bundled runtime not found; downloading LOVE $loveVersion from $zipUrl ..."
    $tempZip = Join-Path $env:TEMP ("love-$loveVersion-win64.zip")
    $tempDir = Join-Path $env:TEMP ("love-$loveVersion-extract-{0}" -f ([guid]::NewGuid().ToString('N')))
    try {
        Invoke-WebRequest -Uri $zipUrl -OutFile $tempZip -UseBasicParsing
        Expand-Archive -Path $tempZip -DestinationPath $tempDir -Force
        $extractedLove = Get-ChildItem -Path $tempDir -Filter 'love.exe' -Recurse -File | Select-Object -First 1
        if (-not $extractedLove) { Fail 'Downloaded LOVE package contains no love.exe.' }
        Copy-Item -Recurse -Force (Split-Path $extractedLove.FullName) $runtimeDest
    } finally {
        Remove-Item $tempZip -Force -ErrorAction SilentlyContinue
        Remove-Item $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
if (-not (Test-Path (Join-Path $runtimeDest 'love.exe'))) { Fail 'LOVE runtime missing after install.' }
# Copy native pathfinding DLL from the player's own Steam install (if present) for full-speed C++ pathfinding.
$nativePathDll = Join-Path $install.Dir 'sa_path_native.dll'
if (Test-Path $nativePathDll) {
    Copy-Item -Force $nativePathDll (Join-Path $runtimeDest 'sa_path_native.dll')
    Copy-Item -Force $nativePathDll (Join-Path $Dest 'sa_path_native.dll')
}
Write-Host "LOVE $loveVersion runtime ready."

# ------------------------------------------------------------------ launcher
$launcher = Join-Path $Dest 'Play Steel Artery - Overhaul.bat'
@(
    '@echo off',
    'REM Steel Artery - Overhaul launcher. Pass extra args through, e.g. --probe smoke',
    'cd /d "%~dp0"',
    '"%~dp0runtime\love.exe" "%~dp0." %*'
) | Set-Content -Path $launcher -Encoding ASCII

$readmeSource = Join-Path $ModRoot 'README.txt'
if (Test-Path $readmeSource) { Copy-Item -Force $readmeSource (Join-Path $Dest 'OVERHAUL_README.txt') }
"Steel Artery Overhaul $($manifest.mod_version)" | Set-Content -Path (Join-Path $Dest '.steel_artery_overhaul') -Encoding ASCII

Write-Host ''
Write-Host "Overhaul installed: $Dest" -ForegroundColor Green
Write-Host "Launch with: $launcher"
Write-Host 'The original Steam installation was not modified.'

if ($Verify) {
    Write-Host 'Running smoke verification (up to 120 s) ...'
    $proc = Start-Process -FilePath (Join-Path $runtimeDest 'love.exe') `
        -ArgumentList @("`"$Dest`"", '--probe', 'smoke') -PassThru -WindowStyle Hidden
    $deadline = (Get-Date).AddSeconds(120)
    while (-not $proc.HasExited -and (Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
        $proc.Refresh()
    }
    if (-not $proc.HasExited) {
        $proc.Kill()
        Fail 'Smoke verification timed out after 120 s.'
    }
    if ($proc.ExitCode -eq 0) {
        Write-Host 'Smoke verification PASSED.' -ForegroundColor Green
    } else {
        Fail "Smoke verification FAILED (exit code $($proc.ExitCode))."
    }
}
exit 0
