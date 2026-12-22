# RISC-V controls the 4×4 array

For the newer local build that adds CPU-controlled bus tests, CPU health
readback, and a first-row score gap, see [CPU integration](CPU_INTEGRATION.md).

Double-click **Show CPU Array Demo.cmd** while the Tang Nano is connected
by USB. Leave the ESP32 and header wiring disconnected for this bench
test. The launcher loads the new FPGA image into SRAM and runs all six
experiments. Look for **ALL SIX EXPERIMENTS PASSED**. The map is saved
as `build/array_map.csv`.

To try one input, open PowerShell in this folder after the image is loaded:

```powershell
python tools\array_lab.py auto probe --low 11 --high 6
```

The laptop submits a seed. The C program in `firmware/room_cpu.c` sees
the request at address `0x110`, starts the 4×4 DSP-backed array at
`0x114`, then polls the same address for completion. It reads each of
the 16 signed scores at `0x140` through `0x17C` and publishes a checksum
and completion number at `0x118` and `0x11C`. The test compares each score
to Python and checks the CPU's checksum independently.

USB command `0x16` submits two seed bytes for the array alone. That
keeps the probe, map, repeat, ties and extremes tests out of the room
sensor and door logic. The alias experiment deliberately sends synthetic
room readings too. USB registers `0x40–0x4F`, `0x5A`, `0x5F` and `0x60`
report scores, labels, the CPU checksum and the CPU completion number.
Host software should wait for completion before submitting another seed.

The [ESP32 bench sketch](firmware/esp32_attendance/esp32_attendance.ino)
also accepts `x` in Arduino Serial Monitor to run seed `(11,6)` through
the wired CPU-array build. Follow the [wiring guide](ESP32_SETUP.md)
for the header connection and the **Load ESP32 FPGA Demo.cmd** launcher.

The labels are names for the highest score in each row of a synthetic
model. The existing hardware generates values from two four-bit seeds.
The current image provides CPU control of that model. An arbitrary
matrix loader, image-processing model and real sensor classification
would require additional interfaces and validation. This launcher uses
SRAM. Power-cycling returns to the image that was last saved in embedded
flash. See the [startup and backup guide](CPU_INTEGRATION.md).
