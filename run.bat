@echo off
REM Launch Steel Artery (modded) with standalone LÖVE 11.5.
REM Usage: run.bat [--shot 10 myname]  (extra args are passed through to the game)
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\build.ps1"
if errorlevel 1 exit /b 1
"%~dp0tools\love-11.5-win64\love.exe" "%~dp0build" %*
