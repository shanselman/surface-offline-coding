@echo off
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-LanInference.ps1" -Model Flash -SwitchModel -PickContext
if errorlevel 1 pause
