@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0load-array-release.ps1" -Profile updated-esp32
set "result=%errorlevel%"
if "%result%"=="0" echo Updated wired FPGA image loaded. Read results on the ESP32 serial port.
pause
exit /b %result%
