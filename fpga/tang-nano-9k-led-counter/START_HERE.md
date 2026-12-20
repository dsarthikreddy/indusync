# C LED counter on Tang Nano 9K

1. Connect the Tang Nano with its USB data cable. Leave the header pins
   disconnected. Close any serial viewer already using COM9.
2. Double-click **Run LED Counter.cmd**. It loads the prepared FPGA
   image into SRAM and opens the USB serial output.
3. Watch the six onboard LEDs. In the window, the same counter runs
   from **00** to **3F** in hexadecimal and then wraps to **00**.
4. Press **Ctrl+]** to close the serial viewer. Double-click
   **Restore Classroom Demo.cmd** to return to the original classroom
   image without unplugging.

To change the speed, open `firmware/room_cpu.c` in Notepad. Make
`1800000u` smaller for a faster count or larger for a slower count.
Save, double-click **Build LED Counter.cmd**, and run the demo again.
The builder automatically compiles C, creates `room_cpu.mem`, and runs
Gowin. The hardware uses six LED bits at address `0x104` and a
256-byte instruction ROM.

The memory aid is **Edit → Build → Run → Watch**.
