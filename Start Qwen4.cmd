@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0LocalCoding.ps1" start llama-qwen4 -PickContext
if errorlevel 1 pause
