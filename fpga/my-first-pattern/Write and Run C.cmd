@echo off
cd /d "%~dp0"
start "" /wait notepad.exe "%~dp0firmware\room_cpu.c"
echo Press any key to build and load what you saved.
pause >nul
powershell -NoProfile -ExecutionPolicy Bypass -File ".\build-room-cpu.ps1"
if errorlevel 1 goto failed
powershell -NoProfile -ExecutionPolicy Bypass -File ".\program-cpu.ps1" -Sram -Bitstream ".\build\compact_full-13m5-classes-cpu-dsp\impl\pnr\compact_full.fs"
if errorlevel 1 goto failed
echo Look at the LEDs on your Tang Nano.
pause
exit /b 0
:failed
echo Build or loading failed. Read the error above.
pause
exit /b 1
