@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0test-only-dma.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
