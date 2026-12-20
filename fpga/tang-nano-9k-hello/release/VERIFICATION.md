# Release verification

The included `room_cpu.fs` was written to the Tang Nano 9K embedded flash.
The USB serial port disappeared when the cable was unplugged and returned
after reconnecting. The following checks ran over USB UART after reconnect,
with no JTAG download between power-on and testing.

| Check | Result |
| --- | --- |
| CPU firmware | Three independent checksum matches and at least two LED output transitions |
| Existing event engines | Both ran their five-instruction programs |
| AI array and labels | All 16 grid scores and four class labels checked |
| Authentication and communications | Bench HMAC matched, reuse was rejected, and five internal loopbacks passed |
| Room control | Warning, timed door close, heartbeat timeout, simulated exit, emergency priority and recovery passed |
| FPGA build | 8,490 logic resources, 6,947 LUTs, and zero setup or hold violations at 13.5 MHz |

The board was tested with USB only. Exit and emergency used bench inputs
and the room outputs were observed over USB.
