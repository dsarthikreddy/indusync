@echo off
cd /d "%~dp0"
python tools\terminal.py auto id && python tools\terminal.py auto compact-demo && python tools\terminal.py auto demo
set "DEMO_RESULT=%ERRORLEVEL%"
pause
exit /b %DEMO_RESULT%
