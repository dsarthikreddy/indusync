@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0test.ps1" %*
set "EDGESOC_RESULT=%ERRORLEVEL%"
pause
exit /b %EDGESOC_RESULT%
