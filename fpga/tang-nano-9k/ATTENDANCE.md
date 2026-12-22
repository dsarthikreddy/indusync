# Attendance and watchdog bench demo

## Try the DMA by typing your own practice messages

On Windows, connect the Tang Nano by USB and close serial viewers.
Double-click **Test Only DMA.cmd**, wait for `DMA>`, then type `ALI`,
`MAYA`, `RAVI`, `TARA`, and `ZARA` one at a time. Press Enter after
each. Record 5 should replace record 1 in slot 1. Type `:slots` to see
the current slots or `:quit` to finish and restore the classroom demo.
The launcher uses temporary SRAM and needs Gowin Programmer and pyserial.
The [FPGA code](rtl/compact_room.sv) and [manual test code](tools/manual_dma.py)
are both included.

Plug in the Tang Nano 9K by USB. Close any serial viewer. Double-click
**Show Attendance Demo.cmd**. The script checks the routed design against
the resource and timing limits, loads SRAM, then runs both classroom and
attendance tests. Look for **ATTENDANCE AND CLASSROOM DEMO PASSED**.
For an automatic test from a fresh SRAM load, open the same launcher again.

The previous build used 8,490 logic resources and 5,575 registers.
With CAN, Ethernet and the PCIe-style link removed and attendance added,
the new build uses 7,211 logic resources and 4,754 registers.
SPI and I²C remain. The tested release in embedded flash is the original
classroom image, which returns at power-on.

## What is working

1. The laptop submits an eight-byte sample event over USB. The FPGA
   computes HMAC-SHA-256 over a domain byte, record number, event bytes,
   and the previous full digest, using the existing SHA engine.
2. The DMA copies the result into a four-entry FPGA RAM ring without CPU
   instructions. The record number advances only after the copy finishes.
   The ring and chain head are volatile.
3. The laptop exports the six sample records to
   `build/attendance-records.json` and writes a count and head checkpoint.
   Its checker alerts on an edit, a missing middle entry or a missing final
   entry. Final-entry detection requires a separately trusted checkpoint.
4. The USB test sends heartbeats to demonstrate normal operation and stops
   them to demonstrate the FPGA watchdog switching to its logical failsafe.
   Simulated exit and emergency priority are checked over USB. No door
   actuator is connected to this bench setup.

The FPGA uses a public bench key and accepts synthetic records. The demo
proves the data path and integrity checks. Real attendance requires trusted
event sources, secret key provisioning, and durable records and checkpoints.

## ESP32 transport

See the [ESP32 wiring and startup guide](ESP32_SETUP.md) for the separately
routed FPGA image and the companion test sketch.

`firmware/AttendanceLink.h` supplies an Arduino-compatible sender for
an already configured UART. Construct `AttendanceLink` with a serial
stream, call `enableBench()`, call `heartbeat()` at a steady 100 ms
cadence, and pass an eight-byte event to `append()`. A positive return
is its committed record number. A zero return means its outcome could
not be confirmed, so reconcile the count before retrying.

The ESP32-S3 project on this laptop is separate. The new header was
prepared for integration, and this run used the laptop as the UART
sender. A dedicated ESP32 UART wiring and live test remain to be done.
Level 3 requires an independent controller capable of acting when the
FPGA has lost power. The FPGA cannot provide that layer by itself.

For other UART senders, append command `0x15` accepts eight bytes in
wire order while bench mode is enabled. Read register `0x5D` for the
last committed sequence and `0x5E` for the attendance marker and ready bit.
Record slot `sequence & 3` starts at register `0x80 + 16 * slot`.
Words 0–2 contain sequence and event. Words 3–10 contain the digest,
least-significant word first.
