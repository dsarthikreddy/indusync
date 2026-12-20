# Tang Nano 9K compact profile

The final combined image routed with **7,664 of 8,640 logic resources**,
including **6,038 LUTs**, 1,590 ALUs, and 36 other resources. This leaves
936 resources below the requested 8,600 ceiling. Gowin reported zero setup
or hold violations at 13.5 MHz. The divided domain's reported Fmax is
27.751 MHz. The signed array uses fabric arithmetic.

The figures above describe the image installed in embedded flash. Build C
remains available as a separate bitstream. The current `compact.tcl`
full-profile build writes the score-label upgrade to
`build/compact_full-13m5-classes`, preserving the original build directory.

The profile combines the standalone room safety logic, two independent
fixed-ROM RV32 instruction engines, a physical 4×4 systolic grid, and
HMAC-SHA-256. The array streams two seeds through staggered row and column
inputs. Each cell accumulates eight signed 4-bit products in 11 bits and
sign-extends the result for readback. This preserves all 16 processing
elements. The compact design divides the 27 MHz oscillator to 13.5 MHz and
keeps the UART at 115200 baud.

Each reduced CPU executes a five-instruction routine. Its checksum is a
demo result. The full simulated cores, fault isolation, and tamper-evident
diary have a larger scope. The HMAC demo uses a public test key and exposes
the 64-bit protocol tag for comparison with Python. It does not exercise the full
session, provisioning, or anti-replay policy on this board.

## Reproduce

```powershell
$env:SMARTROOM_COMPACT_BUSES = '1'
& 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\IDE\bin\gw_sh.exe' .\compact.tcl
& .\test-compact.ps1
& .\show-compact.ps1 -ClassScores
```

The last command loads the upgraded image temporarily into SRAM and runs
USB checks. A power cycle reloads the original flash image. The upgrade
routes at **7,860 of 8,640 logic resources**, 196 more than the flashed
baseline, with zero setup or hold violations at 13.5 MHz. The strict
8,600 ceiling allows 739 more logic resources by count. The routed
design also occupies 4,232 of 4,320 configurable logic slices, so any
additional hardware needs another routing check.

The upgrade scans the 16 existing signed scores in 16 clock cycles and reports the
winning column for each row. Column labels are normal, fire, intruder and
overcrowded. Equal scores select the lower column. The inputs are
synthetic bench vectors. Register `0x5A` returns a `0x434C` identifier in
bits 31:16, ready in bit 8 and four two-bit labels in bits 7:0, with row 0
in the lowest pair. Simulation checks all 256 effective seed combinations
and compares each winning column against an independent calculation.

**Run Compact Demo.cmd** tests the flashed image without programming it.
Windows observed the USB disconnect and reconnect. The room safety sequence,
both CPU checksums, all 16 grid cells, the HMAC tag check and five loopbacks
passed after reconnect with no SRAM download. Gowin reported a flash readback
verification error. The observed cold boot established persistence. See
`build/compact-cold-boot.log` and `build/compact-flash.log`.

**Show Compact Demo.cmd** remains available for a temporary SRAM load of a
timing-verified development build.

The bus profile runs SPI, I²C write and ACK, two CAN nodes, an Ethernet
MAC and the abstract replay link as on-chip digital loopbacks. The
complete RFID/OLED peripheral stacks, ESP32 takeover, full packet/DMA
subsystem, secure model boot and tamper logic remain in the full EdgeSoC.
The compact sign check accepts one tag per sample; it does not implement
the full design's session and replay protocol. No external transceiver,
PHY, physical PCIe lane or header wiring is used for this demo.
