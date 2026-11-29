@echo off
setlocal
set "PROJECT=%~1"
if not defined PROJECT set /p "PROJECT=Enter a project folder, or drag it here and press Enter: "
if not defined PROJECT exit /b 1
set "PROJECT=%PROJECT:"=%"
pushd "%PROJECT%" || (
  echo Could not open that folder.
  pause
  exit /b 1
)
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-OpenCode.ps1"
if errorlevel 1 pause
popd
