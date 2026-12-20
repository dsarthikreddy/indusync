@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0program-cpu.ps1" -Sram
set "result=%errorlevel%"
pause
exit /b %result%
