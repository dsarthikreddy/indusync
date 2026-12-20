@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0show-compact.ps1"
set "DEMO_RESULT=%ERRORLEVEL%"
pause
exit /b %DEMO_RESULT%
