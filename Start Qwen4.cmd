@echo off
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-LanInference.ps1" -Model Qwen4 -SwitchModel -PickContext
if errorlevel 1 pause
