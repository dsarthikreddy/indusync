# Start here — FPGA and C on the Tang Nano 9K

See the [project file guide](../START_HERE.md) for direct links to each
launcher and source file, or open the [saved test results](evidence/README.md).

**Building the full USB SoC in Gowin IDE?** Open
[InduSync.gprj](tang-nano-9k/InduSync.gprj) and follow
[the build steps](tang-nano-9k/README.md#build-the-whole-usb-soc-in-gowin-ide).
To run the new USB dashboard checks using a bundled image, use
[Check Dashboard and Memory.cmd](tang-nano-9k/Check%20Dashboard%20and%20Memory.cmd).

**Checking a board with the integrated startup image?** Double-click
**Check Integrated Startup.cmd** in **tang-nano-9k**. See the
[startup and original backup guide](tang-nano-9k/CPU_INTEGRATION.md).

## Run it in three steps

1. On the indusync GitHub page, click **Code → Download ZIP**. Extract the
   whole ZIP. Open the extracted `fpga` folder.
2. Connect the Tang Nano 9K to Windows with its USB data cable. Leave the
   header pins disconnected for this first test. Use your existing Gowin
   Programmer and Python. If `python -m pip show pyserial` cannot find
   the serial package, run `python -m pip install pyserial` once.
3. Open **tang-nano-9k** and double-click **Show CPU Array Demo.cmd**.
   Look for **ALL SIX EXPERIMENTS PASSED**. It loads a ready-made image
   into temporary FPGA memory and runs the tests over USB.

**Want the original release?** Open **tang-nano-9k** and double-click
**Check CPU Demo.cmd** if that image is already running. If you need to
reload it, run `powershell -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram`
from that folder. Use **Flash CPU Demo.cmd** only when you intend to
replace the startup image in embedded flash.

## Write your first C program in VS Code

1. Open VS Code. Click **File → Open Folder… → fpga → my-first-pattern**.
2. On the left, open **firmware → room_cpu.c**. That is the file to edit.
3. Press **Ctrl+S**, then **Ctrl+Shift+B**. The **Tang Nano: Build and Load C**
   task builds with your installed RISC-V GCC and Gowin, then loads SRAM.
   Look for **Finished.** in the bottom terminal, then watch the LEDs.

If VS Code offers **Configure Build Task**, reopen the **my-first-pattern**
folder itself. A standalone file window does not load the project's task.
You can also double-click **Build and Load C.cmd** in File Explorer.

## Find the source and examples

| Folder | What it contains |
| --- | --- |
| [tang-nano-9k](tang-nano-9k/) | Current SoC source, C firmware, Gowin build, FPGA images, attendance DMA, RISC-V array control, USB tools, and the ESP32 bench sketch |
| [my-first-pattern](my-first-pattern/) | Editable LED pattern with VS Code task and Windows launchers |
| [tang-nano-9k-led-counter](tang-nano-9k-led-counter/START_HERE.md) | Six-LED counter, firmware, and build scripts |
| [tang-nano-9k-hello](tang-nano-9k-hello/HELLO.md) | C LED blink and **Hello** over USB UART |
| [tang-nano-9k-practice](tang-nano-9k-practice/INSTRUCTIONS.md) | Ten instruction and register checks on hardware |
| [tang-nano-9k-tricky](tang-nano-9k-tricky/) | Signed and unsigned comparison and byte-load tests |
| [board-diagnostic](board-diagnostic/) | Gowin project for identifying S1, S2, and the onboard LEDs |
| [SmartRoom_Safety_SoC](../SmartRoom_Safety_SoC/) | Historical builds A/B/C, standalone safety RTL, legacy personalities, and test tools |
| [CLASSYNC_EdgeSoC](../CLASSYNC_EdgeSoC/) | Full SoC research sources, simulation benches, and reference programs |

For a fresh C example, build first. The compiler creates the memory
file automatically. Read the board logs instead of trying to run FPGA C
with the editor's usual Run button.

**More tests:** [CPU array experiments](tang-nano-9k/CPU_ARRAY.md),
[attendance and watchdog](tang-nano-9k/ATTENDANCE.md),
[ESP32 wiring](tang-nano-9k/ESP32_SETUP.md), and
[official RV32I test results](tang-nano-9k/verification/arch-test/README.md).
The updated USB and ESP32 images each use 7,591 logic resources and
pass routed timing at 13.5 MHz. The updated USB image passed on the
Tang Nano. The updated ESP32 image still needs the wired board test.
