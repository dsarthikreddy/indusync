@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0show-compact.ps1" -RoomCpu
set "result=%errorlevel%"
pause
exit /b %result%
