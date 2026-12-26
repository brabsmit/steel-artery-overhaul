<#
.SYNOPSIS
  One-command developer setup for Steel Artery: Grand Rail-Empire Overhaul.
  1. Locates your local Steam installation of Steel Artery: Train City Builder (v1.0.6)
     and extracts the pristine baseline into extracted/ (gitignored, never modified).
  2. Downloads LÖVE 11.5 (win64) into tools/love-11.5-win64/ if not already present.
  3. Reconstructs the editable game/ tree from extracted/ + patches/ + overlay/.
  4. Copies sa_path_native.dll (if present in Steam) and builds build/ via scripts/build.ps1.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\setup_dev.ps1

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\setup_dev.ps1 -SteamPath "D:\SteamLibrary\steamapps\common\Steel Artery Train City Builder" -Verify
#>
param(
    [string]$SteamPath = '',
    [string]$ExePath = '',
    [string]$LoveVersion = '11.5',
    [switch]$Force,
    [switch]$Verify
)
$ErrorActionPreference = 'Stop'

$root       = Split-Path -Parent $PSScriptRoot
$extracted  = Join-Path $root 'extracted'
$gameDir    = Join-Path $root 'game'
$overlayDir = Join-Path $root 'overlay'
$patchesDir = Join-Path $root 'patches'
$loveDir    = Join-Path $root "tools\love-$LoveVersion-win64"

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'git is required on PATH to apply overhaul patches.'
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
        throw "No Steel Artery .exe found under -SteamPath '$Hint'."
    }
    $roots = @()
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
    foreach ($c in @((Join-Path ${env:ProgramFiles(x86)} 'Steam'), (Join-Path $env:ProgramFiles 'Steam'), 'C:\Steam', 'D:\Steam', 'E:\Steam')) {
        if ((Test-Path $c -PathType Container) -and ($c -notin $roots)) { $roots += $c }
    }
    foreach ($r in @($roots)) {
        $vdf = Join-Path $r 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($m in [regex]::Matches((Get-Content -Raw $vdf), '"path"\s+"([^"]+)"')) {
                $extra = $m.Groups[1].Value -replace '\\\\', '\'
                if ((Test-Path $extra -PathType Container) -and ($extra -notin $roots)) { $roots += $extra }
            }
        }
    }
    foreach ($r in $roots) {
        $dir = Join-Path $r 'steamapps\common\Steel Artery Train City Builder'
        $exe = Find-SteelArteryExe -InstallDir $dir
        if ($exe) { return @{ Dir = $dir; Exe = $exe } }
    }
    throw 'Steam install of Steel Artery not found. Pass -SteamPath pointing at steamapps\common\Steel Artery Train City Builder.'
}

# 1. Extract pristine baseline into extracted/ if missing (or -Force)
$install = $null
if (-not (Test-Path (Join-Path $extracted 'main.lua')) -or $Force) {
    $install = if ($ExePath) { @{ Dir = (Split-Path $ExePath); Exe = $ExePath } } else { Find-SteamInstall -Hint $SteamPath }
    Write-Host "Extracting pristine baseline from: $($install.Exe)" -ForegroundColor Cyan
    if (Test-Path $extracted) { Remove-Item -Recurse -Force $extracted }
    New-Item -ItemType Directory -Force -Path $extracted | Out-Null

    $tempLove = Join-Path $env:TEMP ("sa-dev-extract-{0}.zip" -f ([guid]::NewGuid().ToString('N')))
    try {
        $looseLove = Get-ChildItem -Path $install.Dir -Filter '*.love' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($looseLove) {
            Copy-Item -Force $looseLove.FullName $tempLove
        } else {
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
            if ($offset -lt 0) { throw 'Embedded .love archive not found in base .exe.' }
            $in = [System.IO.File]::OpenRead($install.Exe)
            $out = [System.IO.File]::Create($tempLove)
            try {
                $in.Seek($offset, [System.IO.SeekOrigin]::Begin) | Out-Null
                $in.CopyTo($out)
            } finally { $out.Dispose(); $in.Dispose() }
        }
        Expand-Archive -Path $tempLove -DestinationPath $extracted -Force
    } finally {
        Remove-Item $tempLove -Force -ErrorAction SilentlyContinue
    }
    Write-Host "Pristine baseline ready: $extracted" -ForegroundColor Green
} else {
    Write-Host "Pristine baseline already present: $extracted"
}

# 2. Ensure LÖVE 11.5 runtime is installed under tools/love-11.5-win64/
if (-not (Test-Path (Join-Path $loveDir 'love.exe'))) {
    $zipUrl = "https://github.com/love2d/love/releases/download/$LoveVersion/love-$LoveVersion-win64.zip"
    Write-Host "Downloading LÖVE $LoveVersion runtime from $zipUrl ..." -ForegroundColor Cyan
    $tempZip = Join-Path $env:TEMP ("love-$LoveVersion-dev.zip")
    $tempDir = Join-Path $env:TEMP ("love-$LoveVersion-dev-" + [guid]::NewGuid().ToString('N'))
    try {
        Invoke-WebRequest -Uri $zipUrl -OutFile $tempZip -UseBasicParsing
        Expand-Archive -Path $tempZip -DestinationPath $tempDir -Force
        $loveExe = Get-ChildItem -Path $tempDir -Filter 'love.exe' -Recurse -File | Select-Object -First 1
        if (-not $loveExe) { throw 'Downloaded LÖVE zip does not contain love.exe.' }
        New-Item -ItemType Directory -Force -Path (Split-Path $loveDir) | Out-Null
        Copy-Item -Recurse -Force (Split-Path $loveExe.FullName) $loveDir
    } finally {
        Remove-Item -Force $tempZip -ErrorAction SilentlyContinue
        Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
    }
    Write-Host "LÖVE $LoveVersion runtime ready: $loveDir" -ForegroundColor Green
} else {
    Write-Host "LÖVE $LoveVersion runtime already present: $loveDir"
}

# Copy native pathfinding DLL from Steam if available
try {
    if (-not $install) { $install = Find-SteamInstall -Hint $SteamPath }
    $nativeDll = Join-Path $install.Dir 'sa_path_native.dll'
    if (Test-Path $nativeDll) {
        Copy-Item -Force $nativeDll (Join-Path $loveDir 'sa_path_native.dll')
    }
} catch {}

# 3. Reconstruct editable game/ tree from extracted/ + patches/ + overlay/
if (Test-Path $gameDir) {
    if (-not $Force) {
        $ans = Read-Host "game/ already exists. Rebuild it from extracted/ + patches/ + overlay/? [y/N]"
        if ($ans -notmatch '^[yY]') { Write-Host 'Keeping existing game/.' ; $rebuildGame = $false } else { $rebuildGame = $true }
    } else {
        $rebuildGame = $true
    }
} else {
    $rebuildGame = $true
}

if ($rebuildGame) {
    Write-Host "Reconstructing game/ from extracted/ + patches/ + overlay/ ..." -ForegroundColor Cyan
    if (Test-Path $gameDir) { Remove-Item -Recurse -Force $gameDir }
    New-Item -ItemType Directory -Force -Path $gameDir | Out-Null

    # Copy all Lua baseline files into game/
    $extRootLen = (Resolve-Path $extracted).Path.Length
    foreach ($f in Get-ChildItem -Path $extracted -Recurse -File -Filter '*.lua') {
        $rel = $f.FullName.Substring($extRootLen).TrimStart('\', '/')
        $dst = Join-Path $gameDir $rel
        New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
        Copy-Item -Force $f.FullName $dst
    }

    # Apply unified patches into game/ (--directory=game works identically whether
    # $root is a git clone or an extracted GitHub ZIP without .git).
    if (Test-Path $patchesDir) {
        $patchFiles = Get-ChildItem -Path $patchesDir -Recurse -File -Filter '*.patch' | Sort-Object FullName
        foreach ($pf in $patchFiles) {
            $applyOut = & git -C $root -c core.autocrlf=false apply --directory=game --whitespace=nowarn $pf.FullName 2>&1
            if ($LASTEXITCODE -ne 0) {
                throw "Failed applying patch $($pf.FullName): $applyOut"
            }
        }
        Write-Host ("  Applied {0} unified patches." -f $patchFiles.Count)
    }

    # Copy brand-new original overlay files (.lua + custom .pngs)
    if (Test-Path $overlayDir) {
        $ovRootLen = (Resolve-Path $overlayDir).Path.Length
        $ovFiles = Get-ChildItem -Path $overlayDir -Recurse -File
        foreach ($of in $ovFiles) {
            $rel = $of.FullName.Substring($ovRootLen).TrimStart('\', '/')
            $dst = Join-Path $gameDir $rel
            New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
            Copy-Item -Force $of.FullName $dst
        }
        Write-Host ("  Copied {0} original overlay files." -f $ovFiles.Count)
    }
}

# 4. Build runnable build/ tree
& (Join-Path $PSScriptRoot 'build.ps1')
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "build.ps1 failed (exit $LASTEXITCODE)" }

Write-Host ""
Write-Host "Developer workspace ready!" -ForegroundColor Green
Write-Host "  Play       : .\run.bat"
Write-Host "  Edit code  : edit files in game\, then run .\scripts\export_patches.ps1"
Write-Host "  Verify     : .\scripts\verify_release.ps1 -Fast"

if ($Verify) {
    Write-Host ""
    Write-Host "Running smoke probe ..." -ForegroundColor Cyan
    & (Join-Path $loveDir 'lovec.exe') (Join-Path $root 'build') --probe smoke
    if ($LASTEXITCODE -ne 0) { throw "Smoke probe failed (exit $LASTEXITCODE)" }
    Write-Host "Smoke probe PASSED." -ForegroundColor Green
}
exit 0
