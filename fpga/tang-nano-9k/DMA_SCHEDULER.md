# Show DMA and priority scheduling in one minute

For a manual scheduler-only test, double-click **Test Only Scheduler.cmd**.
Type **1** for simultaneous keyboard requests or **2** for the real S1
button test. Read the numbered events from top to bottom. Type **q** to
restore the normal classroom image. The test runs in SRAM.

## Run on the board

1. Connect the Tang Nano 9K by USB only. Leave header pins disconnected. Close Gowin Programmer and any serial viewer.
2. Double-click **Show DMA and Scheduler.cmd** in this folder. Leave the buttons and cable alone until it finishes. This replaces temporary SRAM contents, including unsaved event data. It uses the verified CPU-array USB release, then reloads the original classroom release in SRAM. Flash stays unchanged.
3. Look for **ALL PASSED - CLASSROOM DEMO RESTORED**. Press any key after the prompt. If a run ends early, check the error and the restore message. Once programming has stopped, a power cycle loads the original classroom image on this board.
4. Open **build → dma-scheduler → Viva.html**. This is an offline replay. Open **result.txt** for the board output. Each run reuses this folder. Copy it elsewhere to keep a run. Power-cycle to return to the image saved in flash after an SRAM demo.

Requires the project's Windows Gowin programmer, Python 3.9+ and pyserial. No Vivado window is needed for the live demo.

## What to point to

- Choose **Exit + denied entry together**. Say “I sent a simulated exit and denied entry in the same message. The FPGA logged exit first, access second, then the sensor sample.” All three arrived together. The FPGA timer records milliseconds, so several cycles can share a timestamp.
- Choose **Hazard input**. Say “The sample triggered the hazard. On the next clock, the emergency event won over the fault and mode changes.” The safety circuit allows logical exit independently of the event queue.
- Choose **Heartbeat stopped**. Say “When the heartbeat stopped, the controller entered failsafe. The FPGA recorded the reason and mode change.” Restarting the heartbeat and sending a recovery command returned it to normal.
- Move to the four slots and click **Next**. Say “DMA means direct memory access. Hardware copies a record into memory without a CPU loop. Number five reuses the first record’s slot.” Click **All 64**. Only the newest four remain in FPGA RAM. The laptop collected every record as it arrived.

## Examiner details

The event scheduler in [priority_events.v](rtl/priority_events.v) normally serves the lowest active bit first. Every eighth grant starts the search from a rotating position so lower priorities get turns. There is one pending bit per source. Repeated pending requests of the same kind can merge. The event queue retains the latest 32 entries. This is an event logger, not a CPU task scheduler.

The dedicated attendance DMA in [compact_room.sv](rtl/compact_room.sv) copies eleven 32-bit words per record. The sequence is published after the last word. Slot number is the record number modulo four. The HMAC engine makes the integrity tag. The laptop independently checks it. RAM is volatile, the bench key is public and a trusted external checkpoint is needed to detect tail removal. Only synthetic records and logical door signals were exercised.

See **events.csv** for queue order and **dma.csv** for slot, data and tag. The two queues have different jobs. Attendance uses four slots and classroom events use 32. These are USB bench tests without a wired ESP32 or real door.

## Optional internal simulation

From PowerShell in this folder run `powershell -NoProfile -ExecutionPolicy Bypass -File .\test-dma-priority-sim.ps1` with Vivado installed. Open **build → dma-priority-sim → result.log**. This checks every combination of eight request bits in all 64 scheduler positions, sustained and mixed requests, reset, the eleven transfer cycles, hidden partial records and the sequence limit. These checks run on the laptop.
