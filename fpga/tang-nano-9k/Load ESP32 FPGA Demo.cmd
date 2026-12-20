@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0load-esp32-fpga.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
