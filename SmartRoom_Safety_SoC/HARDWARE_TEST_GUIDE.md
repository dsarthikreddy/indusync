# Hardware test

Build C boots from internal flash on this board. For the final demo, connect
only USB-C and double-click **Show Board Demo.cmd**. The following manual
SRAM steps are for switching images during development.

1. In Gowin IDE, open `build_c.gprj`. In **Process**, double-click **Programmer**.
2. Select the FPGA row and click the pencil. Set **SRAM Mode** and **SRAM Program**.
   Choose `impl/pnr/build_c.fs`, click **Save**, then the green **Program/Configure**
   arrow. Close Programmer.
3. Find the port in **Device Manager → Ports (COM & LPT)**. This board last
   appeared as COM9. The Python terminal uses `pyserial`.
4. Run `python tools/terminal.py COM9 id`. Expect `0x53524F4D`.
5. Run `python tools/terminal.py COM9 heartbeat --seconds 8 --recover`.
   The terminal prints the eight logical outputs. After the heartbeat train
   stops it waits 550 ms and prints the resulting fail-safe status.
6. With the heartbeat stopped, hold S1 for about two seconds. Read `status`
   to check Emergency and Egress. Release S1. If the previous sample is stale,
   explicitly send a fresh sample reflecting the current bench conditions.
   For a clear simulated room use `test-on` and `sample --sample "00 19 00"`.
   Then run the heartbeat train with `--recover`.
7. Run `python tools/terminal.py COM9 demo` to send entry, occupancy and a
   temperature of 41 °C during the heartbeat train. Watch Door open and then
   close while the temperature warning stays active. Run `faults` and `events`
   to inspect history.

If Build C cannot communicate, load Build A in SRAM
and run `python tools/terminal.py COM9 echo`. Power cycling returns to the
Build C flash image.
