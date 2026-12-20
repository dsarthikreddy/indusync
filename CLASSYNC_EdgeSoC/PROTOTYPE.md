# EdgeSoC prototype

The full SystemVerilog design and its simulation models are in this folder.
The Tang Nano USB demonstration is the separate project in
`../SmartRoom_Safety_SoC/`. Its serial protocol differs from the EdgeSoC
byte-stream protocol. Keep the two terminals and bitstreams with their
respective projects.

## Run the full design on the laptop

Double-click **Run EdgeSoC Tests.cmd**. XSim runs eight self-checking suites.
The script returns a failure if any required suite fails or times out.
Open `build/xsim` for the individual logs. The laptop run passed 187 checks
across all eight suites using XSim with optimization disabled. Individual
test and sizing logs are retained under `build/evidence`. To run just the simulated
room controller, open PowerShell in this folder and run

```powershell
& .\test.ps1 -Suite tb_smart_room_controller
```

The FPGA model includes independent Mini-TPU classification and dual RV32I
event-diary engines, priority scheduling, packet/DMA logic, modeled ESP32
takeover, RFID over SPI, OLED over I²C, CAN, an Ethernet MAC, and an abstract
credit/replay link. The security design covers HMAC authentication, replay
checks, built-in model verification, tamper response and entropy health tests.
The external PHY, RFID, display, actuator interlock, and entropy source require
separate hardware validation. The high-speed link model exchanges symbols
and has no physical SERDES implementation.

## Hardware boundary

Gowin mapped the full top to **36,537 logic resources** against the Tang Nano
9K limit of **8,640**. The full top cannot be programmed on this device as it
stands. The USB-only SmartRoom subset fits and uses the onboard buttons and LEDs.
The probe can be repeated with `gw_sh.exe probe_gowin.tcl`. Full integration
requires a larger FPGA or a redesign that time-shares resources, plus board
constraints and external transceivers. The existing classroom firmware remains
the classroom controller.

## ESP32 bench sender

The separate sketch at `esp32/EdgeSoCBench/EdgeSoCBench.ino` implements
CRC-8 framing, a 100 ms heartbeat, an ID read and an HMAC-authenticated write
to the interrupt mask. It compiled with ESP32-S3 Arduino core 2.0.17. The
compile-only helper is `esp32/build.ps1`. Until a
compatible full EdgeSoC target and a separate UART are ready, leave the sketch
unflashed and the header pins unwired. No key is bundled in the sketch.
