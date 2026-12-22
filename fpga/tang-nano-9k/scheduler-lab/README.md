# Standalone Tang Nano priority scheduler

1. Connect the board by USB. If a previous test shows `DMA>`, enter `:quit` there to release the COM port. Close other serial viewers.
2. Open this folder and double-click **Run Standalone Scheduler.cmd**.
3. Wait for `Scheduler>`. Type **1** and press Enter to send Exit, Access, and Sample at exactly the same FPGA clock tick. The first run should show **EXIT > ACCESS > SAMPLE**.
4. Type **2** for Emergency, Fault Change, and Mode Change. Type **3** for all eight events or **4** for Sample alone. Each line reports the hardware's order. Later runs can show the scheduler's rotating turn rule.
5. Type **q** and wait for **PASS: Original classroom demo restored**.

For a clearer side-by-side example, type **5** at `Scheduler>`. It
sends **EXIT and RECOVER together** twice, once on a normal turn and
once on a rotating turn. Watch the **Pick** and **Still waiting** lines.
The same verified hardware output is saved in **build → turn-demo.txt**.

This image contains the original [priority scheduler](../rtl/priority_events.v), [UART](../rtl/uart.v), and the [small lab circuit](scheduler_lab.v). It uses keyboard test patterns. The LEDs and buttons are unused in this image.

To rebuild the Verilog, open PowerShell here and run:

```powershell
& 'C:/Gowin/Gowin_V1.9.11.03_Education_x64/IDE/bin/gw_sh.exe' .\build.tcl
```

The output is `build/impl/pnr/scheduler_lab.fs`. The included image loads into SRAM. The launcher verifies its checksum and reloads the provided classroom image when the test ends.
