# SPI, I²C and USB UART on the Tang Nano 9K

1. Connect the board by USB and close serial viewers and Gowin Programmer.
2. Double-click **Show SPI I2C UART Demo.cmd**. Keep USB connected until **PASS original classroom demo restored** appears. The launcher verifies and loads the included corrected Gowin image into SRAM.
3. Open **build → interfaces → board.txt** for the result. Open **bytes.csv** to see all 256 values. The simulation results are in **build → interface-sim → result.log**.

| Interface | What to point to |
| --- | --- |
| SPI | Show row `A5`. SPI sends the bits most significant first, with an idle-low clock and sampling on the rising edge. The hardware loopback read back the same byte. |
| I²C | Show the same row. The on-chip test device receives write address `0x3C` and the byte, and supplies ACKs. Simulation separately checks that missing ACKs end the transfer and that a retry works. |
| UART | Point to the USB cable and the bad-CRC result. The PC sent frames at 115200 baud, 8N1. A corrupt packet got a negative reply, and a later valid packet still worked. |

The second and third columns of the CSV are derived from the FPGA result register. Result `0x63` means both digital loopbacks passed. The SPI and I²C tests exercise internal FPGA signals. The USB UART test uses the board’s physical USB bridge. An external SPI device, an external I²C device and the ESP32 UART pins need separate wiring and tests. The I²C block supports writes to a seven-bit address. Reads, repeated START, clock stretching and multi-master operation are outside this implementation.

## Build and simulate

In PowerShell in this folder, run `powershell -NoProfile -ExecutionPolicy Bypass -File .\build-room-cpu.ps1` to regenerate the local USB image with Gowin. To test that local image, run `powershell -NoProfile -ExecutionPolicy Bypass -File .\test-interfaces-board.ps1 -LocalBuild`. Run `powershell -NoProfile -ExecutionPolicy Bypass -File .\test-interfaces-sim.ps1` for the low-level RTL checks with Vivado. The live demo requires no Vivado window.
