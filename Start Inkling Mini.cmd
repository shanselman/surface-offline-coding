@echo off
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-LanInference.ps1" -Model Inkling -SwitchModel -PickContext
if errorlevel 1 pause
