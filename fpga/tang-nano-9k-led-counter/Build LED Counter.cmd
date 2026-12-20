@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-room-cpu.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
