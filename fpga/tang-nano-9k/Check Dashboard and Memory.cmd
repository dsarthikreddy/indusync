@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0test-upgrade-board.ps1" -UsbDashboard -Packaged
set "result=%errorlevel%"
pause
exit /b %result%
