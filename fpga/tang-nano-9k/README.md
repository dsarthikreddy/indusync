# IoT SoC

This Tang Nano 9K demo acts like a tiny classroom controller. The new
RISC-V CPU runs a C program that blinks an LED and checks sample messages.
The FPGA also runs two small event engines, a 4×4 scoring array, and
classroom warning and emergency logic.

## Build the whole USB SoC in Gowin IDE

1. Select **File → Open Project** and open [InduSync.gprj](InduSync.gprj).
2. In **Process**, right-click **Place & Route** and choose **Rerun All**.
3. The resulting bitstream is **impl → pnr → InduSync.fs**.

Keep the full project folder together. This project includes
`room_cpu.mem`, a compiled copy of the demo firmware for the RISC-V boot
ROM. Gowin can build using that copy directly. To update it after editing
`firmware/room_cpu.c`, use the existing firmware build script and copy
`build/room-cpu-firmware/room_cpu.mem` over the project-root copy.
The IDE build does not program the board.

## Show the demo in three steps

1. Plug the **Tang Nano 9K** into your Windows laptop with a USB data cable.
   Leave the header pins disconnected.
2. Open this folder and double-click **Check CPU Demo.cmd**. If the CPU
   image is already saved on the board, you can skip the one-time installation
   below. Python is required. Install its serial package once with
   `python -m pip install pyserial`.
3. Look for **CPU DEMO PASSED**. The blinking LED is driven by the C
   program. The text window checks three CPU results, the two event engines,
   all 16 array outputs, four score labels, the test HMAC, and five internal
   communication loopbacks. It also tests door timing, watchdog timeout,
   exit, emergency and recovery using simulated inputs.

## Show DMA and priority scheduling

Double-click **Show DMA and Scheduler.cmd** for a USB-only board test.
Open **build → dma-scheduler → Viva.html** to replay the results.
The launcher restores the classroom image in SRAM and leaves flash unchanged.
See the [short viva guide](DMA_SCHEDULER.md).

See [RISC-V integration](CPU_INTEGRATION.md) for the CPU-controlled
loopbacks, array score gap, and CPU snapshots of room and DMA status.
See the [matrix and journal lab](UPGRADE_LAB.md) for the separate
1 KB ROM, user-supplied matrices and protected attendance session.
See the [display and memory lab](DISPLAY_MEMORY.md) for the dashboard,
128-byte CPU SRAM, and saved accent setting.

The [SPI, I²C and USB UART guide](INTERFACES.md) covers the separate
interface test launcher and its saved byte-by-byte results.

## Install the integrated startup image

Use [the integrated image guide](CPU_INTEGRATION.md) for **Flash Integrated
SoC.cmd** and **Check Integrated Startup.cmd**. The original release is
kept in `release/room_cpu.fs` and has its own restore launcher.

## Restore the original FPGA startup image

Install Gowin Programmer and the USB debugger driver. The script uses
Gowin Education 1.9.11.03 by default. Close any open Gowin Programmer
window or serial terminal. Double-click **Flash CPU Demo.cmd**, press
**Y**, and wait for the instruction to unplug. Unplug the board, count
to five, and reconnect it. Double-click **Check CPU Demo.cmd** to prove
the board started by itself.

The ready-to-use image is [release/room_cpu.fs](release/room_cpu.fs).
If your Programmer is installed in a different folder, run
`powershell -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Programmer "C:\path\to\programmer_cli.exe"`.
To try the image only until the next power cycle, add `-Sram`.

## What to say in the viva

> The C program is running inside the FPGA. It blinks an LED and reads
> classroom test samples. The four-by-four array computes scores in
> parallel. If heartbeat messages stop, the independent room controller
> enters failsafe. The laptop shows each check over USB.

The final build uses **8,490 logic resources**, including **6,947 LUTs**,
and passes 13.5 MHz timing. The four labels come from synthetic inputs.
External sensors and actuators are outside this USB demo. Read the
[build and simulation guide](ROOM_CPU.md) to change the C program, run the
single-cycle and pipelined tests, or reproduce the ASIC synthesis.

For the local development build with the attendance ring, HMAC chain,
and SPI/I²C loopbacks, see the [attendance bench guide](ATTENDANCE.md).

For firmware-driven array control and the six board experiments, see the
[CPU array guide](CPU_ARRAY.md).
