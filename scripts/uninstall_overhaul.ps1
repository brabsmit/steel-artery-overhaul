<#
.SYNOPSIS
  Removes a Steel Artery Overhaul installation. Only the overhaul
  folder is deleted; the original Steam installation is untouched.

.EXAMPLE
  .\uninstall_overhaul.ps1

.EXAMPLE
  .\uninstall_overhaul.ps1 -Dest "D:\Games\Steel Artery - Overhaul" -Force
#>
param(
    [string]$Dest = '',
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
if (-not $Dest) { $Dest = Join-Path $env:LOCALAPPDATA 'Steel Artery - Overhaul' }

if (-not (Test-Path $Dest)) {
    Write-Host "Nothing to remove: '$Dest' does not exist."
    exit 0
}
$fullDest = [System.IO.Path]::GetFullPath($Dest).TrimEnd('\', '/')
if ($fullDest.Length -le 3 -or $fullDest -eq ([System.IO.Path]::GetPathRoot($fullDest)).TrimEnd('\', '/')) {
    Write-Host "ERROR: Refusing to delete drive root '$Dest'." -ForegroundColor Red
    exit 1
}
$hasMarker = (Test-Path (Join-Path $Dest '.steel_artery_overhaul')) -or (Test-Path (Join-Path $Dest 'OVERHAUL_README.txt'))
if (-not $hasMarker) {
    Write-Host "ERROR: Refusing to delete '$Dest' because no Steel Artery Overhaul marker was found." -ForegroundColor Red
    exit 1
}
if (-not $Force) {
    $answer = Read-Host "Delete the overhaul installation at '$Dest'? [y/N]"
    if ($answer -notmatch '^[yY]') { Write-Host 'Aborted.'; exit 0 }
}
Remove-Item -Recurse -Force $Dest
Write-Host "Removed overhaul installation: $Dest" -ForegroundColor Green
Write-Host 'The original Steam installation was not modified.'
exit 0
