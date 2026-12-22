@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
