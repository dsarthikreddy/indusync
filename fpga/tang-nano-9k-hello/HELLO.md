# Hello from the FPGA

Open PowerShell in this folder. Plug in the Tang Nano. Run the following
commands one at a time, stopping if a command reports an error:

```powershell
powershell -ExecutionPolicy Bypass -File .\build-room-cpu.ps1
powershell -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram -Bitstream .\build\compact_full-13m5-classes-cpu-dsp\impl\pnr\compact_full.fs
python -m serial.tools.miniterm COM9 115200
```

The FPGA sends **Hello** repeatedly and toggles the LED. Use
`python -m serial.tools.list_ports` to see the port if yours differs
from COM9. Press **Ctrl+]** to close the viewer. Edit
`firmware/room_cpu.c` to change the C program.
