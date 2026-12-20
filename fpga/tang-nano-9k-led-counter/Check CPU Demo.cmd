@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0check-cpu.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
