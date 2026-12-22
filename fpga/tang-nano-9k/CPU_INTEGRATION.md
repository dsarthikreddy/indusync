# RISC-V integration on the Tang Nano 9K

The CPU now starts the 4×4 array and the SPI and I²C digital loopbacks.
It reads room state, scheduler queue depth, accelerator status and the
attendance DMA's fully committed count. The independent watchdog and
emergency circuitry keep their direct access to room outputs. The
original UART commands, array scores and labels, attendance format, and
loopback result bits retain their meanings.

## Show the integrated startup image

1. Connect the Tang Nano with a USB data cable and close any other serial
   programs. The USB release is `release/indusync-integrated-usb.fs`.
2. Double-click **Check Integrated Startup.cmd**. It reads the running
   board over USB and checks the CPU LED, all 16 array scores for seed
   (11, 6), and a score gap of 16. This check uses no programmer.
3. To deliberately install this release as the power-on image on another
   Tang Nano 9K, use **Flash Integrated SoC.cmd** and answer **Y**. Leave
   USB connected until Gowin finishes. When the script tells you to
   unplug, wait five seconds before reconnecting. Run the startup check.

The original release and its checksum are still in **release →
room_cpu.fs** and **room_cpu.sha256**. **Flash CPU Demo.cmd** restores
that original image as the power-on image. The ESP32 image is a separate
header-UART build for bench wiring, with no need to flash it for USB use.

## Build the RTL again

1. From PowerShell in this folder, run
   `powershell -NoProfile -ExecutionPolicy Bypass -File .\build-room-cpu.ps1`.
2. Plug in the Tang by USB. Close other serial programs.
3. Double-click **Show CPU Integration.cmd**. The launcher checks size
   and timing, verifies the integrated build in temporary SRAM, then
   restores the original classroom image. Read **build →
   cpu-integration → board.txt** for the result.

This development test restores the original release in SRAM afterward.
To return to the image stored in flash, power-cycle the board after all
programming completes. For a quick viva, use **Check Integrated Startup.cmd**.

The optimized USB build routed at **7,574 logic resources** with zero
setup and hold violations at **13.5 MHz**. The initial integrated build
used 7,809 logic resources. The previous USB release used 7,591.
The integrated firmware uses **216 bytes** of the existing 256-byte ROM.

## Connections and places to extend

| CPU address | Operation |
| --- | --- |
| `0x110–0x11C` | Existing array request, start/status, checksum and completion |
| `0x120` | Read the blink phase from the existing FPGA room timer |
| `0x124` | Read the 24-bit sample plus an 8-bit sequence to detect repeated samples |
| `0x128` | Write a byte to run SPI and I²C bench loopbacks. Read hardware status from the same address. |
| `0x12C` | Read the attendance DMA's full 32-bit commit count |
| `0x130`, `0x134`, `0x138` | Publish CPU-observed health, DMA count and row 0 score gap |
| `0x140–0x17C` | Read the 16 unchanged array scores |

The laptop reads the three CPU-published values at USB registers
`0x61–0x63`. Health bits 5:0 contain the queue depth, 13:6 the room
outputs, 16:14 the room mode, 17 array ready, 22:18 bus results,
23 DMA busy, and 24 log ready. The score gap is the highest minus
second-highest score in the first row. A tie gives zero. The gap is
a measure of score separation for this fixed synthetic model.

The firmware uses the existing room timer instead of a software delay
loop, so it can check for incoming requests while the LED blinks. The
hardware scheduler still logs the events. The HMAC engine and DMA still
complete attendance records autonomously. USB UART still transports
commands even when the CPU isn't servicing a bench request.

The RV32I core uses a single carry chain for ADD and SUB. The same core
can be tested in single-cycle and pipelined modes with
`test-room-cpu.ps1`. Rebuild with `build-room-cpu.ps1 -Esp32` to use
the corresponding header-UART profile once the ESP32 is available.

SPI and I²C tests use internal loopbacks. The USB build uses synthetic
inputs. External peripherals, an arbitrary matrix or model loader, and
the larger archived CLASSYNC design require separate work and tests.
