# Architecture

```mermaid
flowchart LR
  USB[Onboard USB bridge] --> RX[UART RX and FIFO]
  RX --> P[Frame and CRC parser]
  P --> R[Register and bench command decode]
  R --> W[Watchdog and simulated sensor inputs]
  S[S1 and S2] --> L[Local exit, long-hold fire and reset]
  W --> C[Safety and room state]
  L --> C
  C --> LED[Six user LEDs]
  C --> E[Event ring]
  E --> R
  R --> TX[Packet encoder, FIFO and UART TX]
  TX --> USB
```

The local button path runs from the FPGA clock and has no dependency on the UART
or event ring. All outputs are bench requests for diagnostics. An eventual
ESP32 interface needs its own synchronized heartbeat input and a separate header
UART, plus a hardware interlock or multiplexer for shared actuator ownership.
The USB bridge already drives the current FPGA RX net.

## ESP32 integration plan

1. Reserve one spare ESP32 UART and one heartbeat output in a copy of the
   CLASSYNC pin map. Check existing camera, RC522, OLED, servo, sensor and
   boot-strapping assignments before assigning pins. Choose spare Tang header
   pins with a documented I/O bank voltage and confirm the board revision.
2. Use the separate header UART for validated commands and diagnostics.
   Synchronize the dedicated heartbeat GPIO into the FPGA clock domain. The
   FPGA watchdog must remain independent of serial traffic and of any future CPU.
3. Exercise heartbeat cadence, unplugged signal, stuck high and stuck low with
   purely logical outputs before connecting a load. Keep a mechanism to observe
   and hand back ownership after qualification and explicit recovery.
4. Design the external hardware ownership/interlock separately from the RTL.
   A bench fixture should demonstrate that each input fault has a known output
   state. Do not wire two push-pull drivers to one actuator signal.

The ESP32 firmware in the cloned repository remains available as the reference
for this later integration. Its uploaded configuration, local credentials and
cloud behavior are outside the current bench test.
