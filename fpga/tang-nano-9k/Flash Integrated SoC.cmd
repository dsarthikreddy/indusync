@echo off
echo This writes the integrated USB image to the Tang Nano embedded flash.
choice /C YN /M "Write this release as the power-on image"
if errorlevel 2 exit /b 0
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0program-cpu.ps1" -Integrated
set "result=%errorlevel%"
pause
exit /b %result%
