# Known limitations

- Build C passed SRAM acceptance and cold boot. Builds A and B have simulation and Gowin build results but no new physical acceptance run.
- Event writes use pending requests with priority and a rotating service slot. Packet processing serves one request at a time. It does not yet schedule independent command producers by priority.
- Register reads use the command decoder directly. A separate memory-mapped request/ack bus, per-fault counters, and configurable policies per hazard remain open.
- The heartbeat is driven by UART commands in the bench build. The dedicated external GPIO interface, independent actuator interlock, and physical ESP32 integration are future work.
- The Python terminal requires pyserial. It checks the project-local `build/python-packages` directory as well as Python's normal module search path.
- No ESP32, real sensors, actuators, CPU observer, AI, or hardware authentication are required for the current bench setup.
