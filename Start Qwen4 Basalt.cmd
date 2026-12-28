@echo off
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Basalt.ps1"
if errorlevel 1 pause
