@echo off
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Basalt.ps1" -Model Flash
if errorlevel 1 pause
