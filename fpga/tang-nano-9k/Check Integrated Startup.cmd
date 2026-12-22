@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0check-integrated-startup.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
