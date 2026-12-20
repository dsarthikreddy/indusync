@echo off
echo This replaces the startup image in the Tang Nano 9K flash.
choice /C YN /M "Write the CPU demo to flash"
if errorlevel 2 exit /b 0
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0program-cpu.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
