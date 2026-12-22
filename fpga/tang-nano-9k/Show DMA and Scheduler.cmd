@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0test-dma-priority-board.ps1"
set "result=%errorlevel%"
if not "%result%"=="0" echo Test did not finish. Check the error above.
pause
exit /b %result%
