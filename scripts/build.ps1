<#
.SYNOPSIS
  Assemble a playable build/ from the pristine extracted/ assets overlaid
  with the editable Lua tree in game/. Assets are never edited in place.
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$src  = Join-Path $root 'extracted'
$lua  = Join-Path $root 'game'
$dst  = Join-Path $root 'build'

if (-not (Test-Path $src)) { throw "Missing pristine baseline: $src" }
if (-not (Test-Path $lua)) { throw "Missing Lua tree: $lua" }

if (Test-Path $dst) { Remove-Item -Recurse -Force $dst }
Copy-Item -Recurse -Force $src $dst

# Overlay every Lua file (and any other editable text) from game/.
# PNGs are included so new building sprites added under game/ reach build/;
# existing PNGs in game/ are byte-identical mirrors of extracted/.
Get-ChildItem -Path $lua -Recurse -File | Where-Object {
    $_.Extension -in '.lua', '.png' -or $_.Name -in 'conf.lua'
} | ForEach-Object {
    $rel = $_.FullName.Substring($lua.Length).TrimStart('\', '/')
    $target = Join-Path $dst $rel
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Copy-Item -Force $_.FullName $target
}

Write-Host "Built $dst"
