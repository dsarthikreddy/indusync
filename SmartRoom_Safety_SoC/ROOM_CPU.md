# Programmable classroom CPU

The optional CPU image adds a programmable room CPU beside the two
existing fixed-program event engines and the 4×4 array. It reads bench
samples through a memory-mapped register and writes a result and the
board's blink LED from C. The dedicated safety logic still owns the
other five LEDs and the room-control outputs. The original embedded
flash image can still start the original demo at power-on.

Gowin routed the combined image at **8,490 logic resources** with zero
setup or hold violations at 13.5 MHz. All 16 grid multipliers use
DSP hardware, preserving the grid dimensions and freeing fabric logic.

## Try it on the Tang Nano

Connect only the USB cable. Close any serial terminal and Gowin
Programmer window. Double-click **Show CPU Demo.cmd** in this folder,
or run this in PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\show-compact.ps1 -RoomCpu
```

The script validates routed resources and timing before loading temporary
SRAM. It checks C output, the LED output, both original cores, all grid
scores, four class labels, HMAC and the five digital loopbacks. It then
runs the room warning, automatic closing, watchdog, exit, emergency and
recovery checks using synthetic inputs. Unplugging and reconnecting USB
restores the flash image.

## Build and simulate

```powershell
powershell -ExecutionPolicy Bypass -File .\test-room-cpu.ps1
powershell -ExecutionPolicy Bypass -File .\test-compact.ps1 -GridDsp
powershell -ExecutionPolicy Bypass -File .\build-room-cpu.ps1
```

The first script runs the same self-checking assembly in the single-cycle
core and the two-stage fetch/execute core. It checks arithmetic, shifts,
comparisons, jumps, branch flushing, zero register, little-endian byte
and halfword loads/stores, and the misaligned-store halt. Sequential
data dependencies go through the register file because the register
write completes before the next instruction executes. The second script
checks the DSP-backed grid with official Gowin simulation models. The
last script cross-compiles the C to RV32I instructions, then rebuilds the
bitstream without loading it. Add `-Board` to build, load SRAM and run
the board tests. Use `-Compiler` if your RV32 GCC lives outside Arduino's
ESP32 tools directory.

The CPU has 32 architectural registers and a zero-wait local bus.
The board profile uses 256 bytes of firmware ROM and 64 bytes of scratch
RAM. The firmware reads the latest sample at `0x100`, writes its LED
bit at `0x104`, and writes its checksum at `0x108`. The USB registers
`0x5B` and `0x5C` expose CPU status and the checksum. Firmware changes
require rebuilding the bitstream. The core implements bare-metal RV32I
integer instructions and halts on illegal instructions, misaligned
accesses, ECALL or EBREAK. This profile provides no privilege modes,
interrupt controller, operating system or general program loader.

## Chip synthesis

The portable CPU was synthesized and mapped to Sky130 standard cells
using Yosys. The cell netlist and synthesis log are in
`build/room_cpu_sky130_netlist.v` and `build/room-cpu-asic-sky130.log`.
The synthesis recipe is `asic/room_cpu/synth-sky130.ys`, run from this
folder with the Sky130 Liberty file in `build/`.

On a machine with OpenLane 2 and its Sky130 PDK, the physical-design
configuration can be run from this folder with
`openlane asic/room_cpu/config.json`. The Windows host has no WSL,
Docker or OpenLane environment, so physical design and GDS generation
were unavailable here.
