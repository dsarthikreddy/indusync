@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0test-cpu-integration-board.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
