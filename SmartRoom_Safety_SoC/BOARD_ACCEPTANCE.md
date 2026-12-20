# Tang Nano USB-only acceptance

Build C was programmed into SRAM and tested on COM9, with the header pins unwired.

| Check | Observed result |
| --- | --- |
| FPGA identity | Register 0x00 returned 0x53524F4D |
| Heartbeat qualification | Status reached NORMAL |
| Simulated entry and 41 °C | Door, fan, lights and warning requests turned on |
| Entry timeout | Door request turned off while heartbeat continued |
| Heartbeat stopped | FAILSAFE appeared with the fan request off |
| S1 held and released | EMERGENCY latched, EGRESS and DOOR on, FAN off |
| Explicit recovery | Fresh neutral sensor sample and valid heartbeats returned the board to NORMAL |
| S2 tapped | Emergency cleared and a sample write returned NAK 04 because bench mode was disabled |

Build C is now the embedded-flash power-on image. Gowin finished the write but
reported a readback verification error. Windows then observed COM9 disconnect
and reconnect. Without an SRAM download, Build C returned its ID and passed the
heartbeat, simulated-entry, timed-close and fail-safe demonstration. The
evidence is in `build/build-c-cold-boot.log`. The full EdgeSoC was not loaded.
