<#
.SYNOPSIS
  Exports clean-room open-source changes from your local game/ workspace into:
    - overlay/  (100% original brand-new files not present in extracted/)
    - patches/  (unified git .patch diffs for modified base-game files)

  Zero unmodified or whole base-game files are ever written to overlay/ or
  patches/, keeping the public Git repository clean-room and contributor-friendly.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\export_patches.ps1
#>
param(
    [switch]$VerifyRoundTrip
)
$ErrorActionPreference = 'Stop'

$root       = Split-Path -Parent $PSScriptRoot
$extracted  = Join-Path $root 'extracted'
$gameDir    = Join-Path $root 'game'
$overlayDir = Join-Path $root 'overlay'
$patchesDir = Join-Path $root 'patches'

if (-not (Test-Path $extracted)) { throw "Missing pristine baseline: $extracted (run scripts\setup_dev.ps1 first)" }
if (-not (Test-Path $gameDir))   { throw "Missing editable workspace: $gameDir (run scripts\setup_dev.ps1 first)" }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "git is required on PATH." }

if (Test-Path $overlayDir) { Remove-Item -Recurse -Force $overlayDir }
if (Test-Path $patchesDir) { Remove-Item -Recurse -Force $patchesDir }
New-Item -ItemType Directory -Force -Path $overlayDir | Out-Null
New-Item -ItemType Directory -Force -Path $patchesDir | Out-Null

$newCount = 0
$modCount = 0
$expectedHashes = @{}

$gameRootLen = (Resolve-Path $gameDir).Path.Length
$files = Get-ChildItem -Path $gameDir -Recurse -File | Sort-Object FullName

Push-Location $root
try {
    foreach ($file in $files) {
        if ($file.Name -eq '.gitignore') { continue }
        $relWin = $file.FullName.Substring($gameRootLen).TrimStart('\', '/')
        $relPosix = $relWin -replace '\\', '/'
        $baseFile = Join-Path $extracted $relWin

        if (-not (Test-Path $baseFile)) {
            $dst = Join-Path $overlayDir $relWin
            New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
            Copy-Item -Force $file.FullName $dst
            $expectedHashes[$relPosix] = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            $newCount++
            continue
        }

        $hNew = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash
        $hOld = (Get-FileHash -Path $baseFile -Algorithm SHA256).Hash
        if ($hNew -eq $hOld) { continue }

        $expectedHashes[$relPosix] = $hNew.ToLowerInvariant()

        # Generate an exact raw-byte unified diff via git diff --no-index
        $patchOut = Join-Path $patchesDir ($relWin + '.patch')
        New-Item -ItemType Directory -Force -Path (Split-Path $patchOut) | Out-Null

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'git'
        $psi.WorkingDirectory = $root
        $psi.Arguments = "-c core.autocrlf=false diff --no-index --binary -- `"extracted/$relPosix`" `"game/$relPosix`""
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        $ms = New-Object System.IO.MemoryStream
        $proc.StandardOutput.BaseStream.CopyTo($ms)
        $stderr = $proc.StandardError.ReadToEnd()
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 1) {
            throw "git diff failed for $relPosix (exit $($proc.ExitCode)): $stderr"
        }

        # Rewrite diff paths from extracted/<rel> and game/<rel> to a/<rel> and b/<rel>
        # using ISO-8859-1 so every raw byte (including UTF-8 and CRLF) is preserved verbatim.
        $latin1 = [System.Text.Encoding]::GetEncoding('ISO-8859-1')
        $raw = $latin1.GetString($ms.ToArray())
        $escRel = [regex]::Escape($relPosix)
        $raw = [regex]::Replace($raw, "(?m)^diff --git a/extracted/$escRel b/game/$escRel", "diff --git a/$relPosix b/$relPosix")
        $raw = [regex]::Replace($raw, "(?m)^--- a/extracted/$escRel", "--- a/$relPosix")
        $raw = [regex]::Replace($raw, "(?m)^\+\+\+ b/game/$escRel", "+++ b/$relPosix")
        [System.IO.File]::WriteAllBytes($patchOut, $latin1.GetBytes($raw))
        $modCount++
    }
} finally {
    Pop-Location
}

Write-Host "Exported clean-room overhaul sources:" -ForegroundColor Green
Write-Host "  overlay/ : $newCount brand-new original files"
Write-Host "  patches/ : $modCount unified .patch diffs against Steam v1.0.6 baseline"

if ($VerifyRoundTrip) {
    Write-Host ""
    Write-Host "Verifying bit-for-bit round-trip reconstruction in TEMP ..." -ForegroundColor Cyan
    $tmp = Join-Path $env:TEMP ("sa-roundtrip-" + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        # Copy only patched baseline files + overlay to verify exact reconstruction quickly
        $patchFiles = Get-ChildItem -Path $patchesDir -Recurse -File -Filter '*.patch' | Sort-Object FullName
        $patchRootLen = (Resolve-Path $patchesDir).Path.Length
        foreach ($pf in $patchFiles) {
            $relPatch = $pf.FullName.Substring($patchRootLen).TrimStart('\', '/')
            $relTarget = $relPatch.Substring(0, $relPatch.Length - 6)
            $srcBase = Join-Path $extracted $relTarget
            $dstTarget = Join-Path $tmp $relTarget
            New-Item -ItemType Directory -Force -Path (Split-Path $dstTarget) | Out-Null
            Copy-Item -Force $srcBase $dstTarget
        }
        Push-Location $tmp
        try {
            foreach ($pf in $patchFiles) {
                $applyOut = & git -c core.autocrlf=false apply --whitespace=nowarn $pf.FullName 2>&1
                if ($LASTEXITCODE -ne 0) {
                    throw "Round-trip git apply failed on $($pf.Name): $applyOut"
                }
            }
        } finally {
            Pop-Location
        }
        # Overlay new files
        $overlayRootLen = (Resolve-Path $overlayDir).Path.Length
        foreach ($of in Get-ChildItem -Path $overlayDir -Recurse -File) {
            $rel = $of.FullName.Substring($overlayRootLen).TrimStart('\', '/')
            $dst = Join-Path $tmp $rel
            New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
            Copy-Item -Force $of.FullName $dst
        }
        # Verify SHA-256 of every single new & modified file
        $mismatches = 0
        foreach ($relPosix in ($expectedHashes.Keys | Sort-Object)) {
            $rebuilt = Join-Path $tmp ($relPosix -replace '/', '\')
            if (-not (Test-Path $rebuilt)) {
                Write-Host "  MISSING: $relPosix" -ForegroundColor Red
                $mismatches++
                continue
            }
            $hActual = (Get-FileHash -Path $rebuilt -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($hActual -ne $expectedHashes[$relPosix]) {
                Write-Host "  MISMATCH: $relPosix" -ForegroundColor Red
                $mismatches++
            }
        }
        if ($mismatches -gt 0) {
            throw "Round-trip verification FAILED with $mismatches mismatch(es)!"
        }
        Write-Host ("Round-trip SHA-256 verification PASSED: {0}/{0} files bit-for-bit identical!" -f $expectedHashes.Count) -ForegroundColor Green
    } finally {
        Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    }
}
exit 0
