@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File ".\program-cpu.ps1" -Sram -Bitstream ".\build\compact_full-13m5-classes-cpu-dsp\impl\pnr\compact_full.fs"
if errorlevel 1 goto failed
python -m serial.tools.miniterm COM9 115200
exit /b %errorlevel%
:failed
pause
exit /b 1
