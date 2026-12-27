<#
.SYNOPSIS
  End-to-end production release gate for Steel Artery: Grand Rail-Empire Overhaul.
  1. Checks Lua syntax across all game/**/*.lua files via LOVE's LuaJIT compiler.
  2. Rebuilds build/ via scripts/build.ps1.
  3. Runs the full headless probe regression suite (isolated in "Steel Artery Overhaul Probe").
  4. Repackages dist/SteelArtery-Overhaul, release ZIP, SteamCMD VDF, and SHA256SUMS.txt.
  5. Verifies hardened install_overhaul.ps1 (-Force -Verify), native DLL & marker presence,
     refusal to wipe an unmarked non-empty folder, and clean uninstall_overhaul.ps1 removal.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\verify_release.ps1

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\verify_release.ps1 -Fast
#>
param(
    [switch]$Fast,
    [switch]$SkipPackage,
    [int]$ProbeTimeoutSec = 150
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$love = Join-Path $root 'tools\love-11.5-win64\lovec.exe'
if (-not (Test-Path $love)) { throw "Missing bundled LÖVE console binary: $love" }

function Write-Stage {
    param([string]$Title)
    Write-Host ""
    Write-Host ("=== " + $Title + " ===") -ForegroundColor Cyan
}

# 1. Build merged working tree
Write-Stage "1/5 Build merged working tree"
& (Join-Path $PSScriptRoot 'build.ps1')
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "build.ps1 failed (exit $LASTEXITCODE)" }

# 2. Lua syntax validation across all game/**/*.lua using LuaJIT loadfile
Write-Stage "2/5 Lua syntax check (all game/**/*.lua)"
$syntaxDir = Join-Path $env:TEMP ("sa-syntax-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $syntaxDir | Out-Null
try {
    $gameDirLua = ($root + '\game').Replace('\', '\\')
    $mainLua = @"
function love.load()
    local root = "$gameDirLua"
    local p = io.popen('cmd /c dir /s /b "' .. root .. '\\*.lua"')
    local checked, bad = 0, 0
    for file in p:lines() do
        checked = checked + 1
        local fn, err = loadfile(file)
        if not fn then
            bad = bad + 1
            print("SYNTAX ERROR: " .. tostring(err))
        end
    end
    p:close()
    print(string.format("[syntax] checked=%d errors=%d", checked, bad))
    love.event.quit(bad == 0 and 0 or 1)
end
"@
    [System.IO.File]::WriteAllText((Join-Path $syntaxDir 'main.lua'), $mainLua, (New-Object System.Text.UTF8Encoding($false)))
    $confLua = "function love.conf(t) t.window = nil; t.modules.window = false; t.modules.graphics = false; t.modules.audio = false end`n"
    [System.IO.File]::WriteAllText((Join-Path $syntaxDir 'conf.lua'), $confLua, (New-Object System.Text.UTF8Encoding($false)))
    $out = & $love $syntaxDir 2>&1
    $ec = $LASTEXITCODE
    $out | ForEach-Object { Write-Host $_ }
    if ($ec -ne 0) { throw "Lua syntax check failed (exit $ec)" }
} finally {
    Remove-Item -Recurse -Force $syntaxDir -ErrorAction SilentlyContinue
}

# 3. Headless regression & performance probe suite (isolated probe save identity)
Write-Stage "3/5 Headless regression probe suite"
$probes = if ($Fast) {
    @('smoke', 'qa_fixes', 'trade', 'saveload', 'saveatomic', 'overhaul15', 'overhaul16', 'overhaul17')
} else {
    @(
        'smoke', 'saveload', 'saveatomic', 'freeplay', 'decline', 'tutorial',
        'trade', 'resign', 'prodctl',
        'overhaul8', 'overhaul9', 'overhaul10', 'overhaul11', 'overhaul12',
        'overhaul13', 'overhaul14', 'overhaul15', 'overhaul16', 'overhaul17',
        'qa_fixes', 'perfB'
    )
}

$passed = 0
$failed = @()
foreach ($probeName in $probes) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $outFile = Join-Path $env:TEMP ("sa-probe-$probeName-out.txt")
    $errFile = Join-Path $env:TEMP ("sa-probe-$probeName-err.txt")
    $proc = Start-Process -FilePath $love `
        -ArgumentList @("`"$root\build`"", '--probe', $probeName) `
        -NoNewWindow -PassThru `
        -RedirectStandardOutput $outFile `
        -RedirectStandardError $errFile
    $null = $proc.Handle  # Ensure .NET caches ExitCode on Windows PowerShell 5.1
    $exited = $proc.WaitForExit($ProbeTimeoutSec * 1000)
    $sw.Stop()
    if (-not $exited) {
        try { $proc.Kill() } catch {}
        Write-Host ("  FAIL  {0,-12} TIMEOUT after {1}s" -f $probeName, $ProbeTimeoutSec) -ForegroundColor Red
        $failed += $probeName
        continue
    }
    $stdout = if (Test-Path $outFile) { Get-Content -Raw $outFile } else { '' }
    $stderr = if (Test-Path $errFile) { Get-Content -Raw $errFile } else { '' }
    Remove-Item -Force $outFile, $errFile -ErrorAction SilentlyContinue
    if ($proc.ExitCode -eq 0 -and ($stdout -notmatch 'BOOT/RUNTIME CRASH')) {
        $passed++
        Write-Host ("  PASS  {0,-12} ({1:F1}s)" -f $probeName, $sw.Elapsed.TotalSeconds) -ForegroundColor Green
    } else {
        Write-Host ("  FAIL  {0,-12} (exit {1}, {2:F1}s)" -f $probeName, $proc.ExitCode, $sw.Elapsed.TotalSeconds) -ForegroundColor Red
        if ($stdout) { Write-Host $stdout }
        if ($stderr) { Write-Host $stderr }
        $failed += $probeName
    }
}
Write-Host ("Probes summary: {0}/{1} PASS" -f $passed, $probes.Count)
if ($failed.Count -gt 0) {
    throw ("Probe suite failed: " + ($failed -join ', '))
}

if ($SkipPackage) {
    Write-Host "Release gate PASSED (-SkipPackage)." -ForegroundColor Green
    exit 0
}

# 4. Repackage distribution bundle, Setup EXE, ZIP, VDF, and SHA256SUMS.txt
Write-Stage "4/5 Repackage release artifacts"
& (Join-Path $PSScriptRoot 'package_workshop.ps1')
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "package_workshop.ps1 failed (exit $LASTEXITCODE)" }

# 5. End-to-end hardened Steam installer & uninstaller verification
Write-Stage "5/5 Hardened Steam installer & uninstaller verification"
$testDest = Join-Path $env:TEMP ("SteelArtery-ReleaseGate-" + [guid]::NewGuid().ToString('N'))
$guardDir = Join-Path $env:TEMP ("SteelArtery-GuardTest-" + [guid]::NewGuid().ToString('N'))
try {
    # 5a. Negative safety test: installer & uninstaller MUST refuse unmarked non-empty folders
    New-Item -ItemType Directory -Force -Path $guardDir | Out-Null
    Set-Content -Path (Join-Path $guardDir 'precious_user_file.txt') -Value 'do not delete'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'dist\SteelArtery-Overhaul\install_overhaul.ps1') -Dest $guardDir -Force | Out-Null
    if ($LASTEXITCODE -eq 0 -or -not (Test-Path (Join-Path $guardDir 'precious_user_file.txt'))) {
        throw "Installer safety guard FAILED: unmarked non-empty folder was not protected!"
    }
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'dist\SteelArtery-Overhaul\uninstall_overhaul.ps1') -Dest $guardDir -Force | Out-Null
    if ($LASTEXITCODE -eq 0 -or -not (Test-Path (Join-Path $guardDir 'precious_user_file.txt'))) {
        throw "Uninstaller safety guard FAILED: unmarked non-empty folder was not protected!"
    }
    Write-Host "  Safety guard PASS: unmarked non-empty directory refused by installer & uninstaller." -ForegroundColor Green

    # 5b. Full install + smoke verify
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'dist\SteelArtery-Overhaul\install_overhaul.ps1') -Dest $testDest -Force -Verify
    if ($LASTEXITCODE -ne 0) { throw "install_overhaul.ps1 -Verify failed (exit $LASTEXITCODE)" }
    $hasDll = Test-Path (Join-Path $testDest 'runtime\sa_path_native.dll')
    $hasMarker = Test-Path (Join-Path $testDest '.steel_artery_overhaul')
    $hasReadme = Test-Path (Join-Path $testDest 'OVERHAUL_README.txt')
    if (-not $hasMarker -or -not $hasReadme) {
        throw "Installed copy missing required files (marker=$hasMarker readme=$hasReadme)"
    }
    Write-Host "  Install checks PASS: sa_path_native.dll=$hasDll marker=$hasMarker readme=$hasReadme" -ForegroundColor Green

    # 5c. Clean uninstall
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'dist\SteelArtery-Overhaul\uninstall_overhaul.ps1') -Dest $testDest -Force
    if ($LASTEXITCODE -ne 0 -or (Test-Path $testDest)) {
        throw "uninstall_overhaul.ps1 did not cleanly remove test install"
    }
    Write-Host "  Uninstall PASS: clean removal verified." -ForegroundColor Green

    # 5d. Standalone Setup EXE end-to-end verification (safety guard + install + smoke + uninstall)
    $setupExe = Get-ChildItem -Path (Join-Path $root 'dist') -Filter 'SteelArtery-Overhaul-Setup-v*.exe' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $setupExe) { throw "Missing compiled standalone installer EXE in dist/" }
    $exeDest = Join-Path $env:TEMP ("SteelArtery-ExeGate-" + [guid]::NewGuid().ToString('N'))
    try {
        # Safety guard: Setup EXE MUST refuse unmarked non-empty folder
        $pGuard = Start-Process -FilePath $setupExe.FullName -ArgumentList @('--install', '--no-shortcuts', '--dest', "`"$guardDir`"") -PassThru
        $null = $pGuard.Handle
        $pGuard.WaitForExit()
        if ($pGuard.ExitCode -eq 0 -or -not (Test-Path (Join-Path $guardDir 'precious_user_file.txt'))) {
            throw "Setup EXE safety guard FAILED: unmarked folder was not protected!"
        }
        Write-Host "  Setup EXE safety guard PASS." -ForegroundColor Green

        # Full headless install + built-in smoke verify
        $pInst = Start-Process -FilePath $setupExe.FullName -ArgumentList @('--install', '--no-shortcuts', '--verify', '--dest', "`"$exeDest`"") -PassThru
        $null = $pInst.Handle
        $pInst.WaitForExit()
        if ($pInst.ExitCode -ne 0) { throw "Setup EXE --install --verify failed (exit $($pInst.ExitCode))" }
        if (-not (Test-Path (Join-Path $exeDest 'runtime\love.exe')) -or -not (Test-Path (Join-Path $exeDest '.steel_artery_overhaul')) -or -not (Test-Path (Join-Path $exeDest 'overhaul.ico'))) {
            throw "Setup EXE install missing expected runtime/marker/icon files."
        }
        Write-Host "  Setup EXE install + smoke verify PASS ($($setupExe.Name))." -ForegroundColor Green

        # Clean headless uninstall
        $pUn = Start-Process -FilePath $setupExe.FullName -ArgumentList @('--uninstall', '--quiet', '--dest', "`"$exeDest`"") -PassThru
        $null = $pUn.Handle
        $pUn.WaitForExit()
        if ($pUn.ExitCode -ne 0 -or (Test-Path $exeDest)) {
            throw "Setup EXE --uninstall failed (exit $($pUn.ExitCode))"
        }
        Write-Host "  Setup EXE uninstall PASS." -ForegroundColor Green
    } finally {
        Remove-Item -Recurse -Force $exeDest -ErrorAction SilentlyContinue
    }
} finally {
    Remove-Item -Recurse -Force $testDest -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $guardDir -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "ALL RELEASE GATE CHECKS PASSED." -ForegroundColor Green
exit 0
