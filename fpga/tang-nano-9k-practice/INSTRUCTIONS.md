# Ten checks on the Tang Nano

Open PowerShell in this folder and connect the Tang Nano. Run:

```powershell
powershell -ExecutionPolicy Bypass -File .\build-room-cpu.ps1
powershell -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram -Bitstream .\build\compact_full-13m5-classes-cpu-dsp\impl\pnr\compact_full.fs
python .\tools\check-instructions.py COM9
```

Look for **10/10 passed**. The C file is `firmware/room_cpu.c`.
The reader shows PASS or FAIL for arithmetic, logic, shift, store,
load, branch, jump and the zero register. Substitute your COM port
if it differs. Restore the classroom image by rerunning
`program-cpu.ps1 -Sram` without the custom bitstream path.
