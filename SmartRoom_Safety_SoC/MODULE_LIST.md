# RTL modules

| Module | Function |
| --- | --- |
| build_a, build_b, build_c | Gowin top modules selecting the build |
| smartroom_top | Clock enables, buttons, watchdog, safety state, events and diagnostic decode |
| uart_rx, uart_tx | 8N1 serial receive and transmit |
| byte_fifo | Parameterized power-of-two queue with simultaneous push and pop |
| packet_uart | Framed payload parsing, timeout, CRC and response serialization |
| priority_events | Pending event arbitration with periodic rotating service |

`rtl/files.f` is the common source list. `tools/make_projects.py` also creates the single-file Build C export under `build/`.
