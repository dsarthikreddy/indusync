# Next steps

1. Extend arbitration to multiple diagnostic producers and add the independent hardware-heartbeat input and memory-mapped request/ack bus.
2. Extend regression to cover A and B, production timer boundaries, event ring wrap, scheduler fairness, and recovery under contention. Capture selected waveforms.
3. Build C already passed USB-only SRAM and flash cold-boot testing. Repeat
   that acceptance after future RTL or timing-constraint changes.
4. Plan the ESP32 handoff on separate pins and verify the actuator interlock on a bench fixture before using real outputs. Review the existing CLASSYNC pin map first.
5. Evaluate a read-only CPU observer after the safety milestone passes. Leave inference and authenticated interfaces outside that control path.
