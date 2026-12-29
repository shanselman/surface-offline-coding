@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0LocalCoding.ps1" %*
set RESULT=%ERRORLEVEL%
if not "%RESULT%"=="0" if "%~1"=="" pause
exit /b %RESULT%
