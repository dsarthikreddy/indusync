@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0test-only-scheduler.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
