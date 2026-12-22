# Find anything in InduSync

On GitHub, open **Code** and press **T** or click **Go to file**. Type part of a filename, such as `manual_dma.py`. For the Windows demos, choose **Code → Download ZIP**, extract the ZIP, and open the named folder on your laptop.

## Tang Nano 9K

| I want to… | Open this |
| --- | --- |
| Open the entire SoC in Gowin IDE | [InduSync.gprj](fpga/tang-nano-9k/InduSync.gprj) · [What to click](fpga/tang-nano-9k/README.md#build-the-whole-usb-soc-in-gowin-ide) |
| See the FPGA dashboard and test the memory | [Display and memory guide](fpga/tang-nano-9k/DISPLAY_MEMORY.md) · [Windows launcher](fpga/tang-nano-9k/Check%20Dashboard%20and%20Memory.cmd) · [Saved output](fpga/evidence/dashboard.html) |
| Try custom matrices and the attendance journal | [Array and journal guide](fpga/tang-nano-9k/UPGRADE_LAB.md) · [Windows launcher](fpga/tang-nano-9k/Test%20Matrix%20and%20Safe%20Journal.cmd) |
| Start with the FPGA or write my first C program | [FPGA beginner guide](fpga/README.md) · [Editable C source](fpga/my-first-pattern/firmware/room_cpu.c) |
| Test only DMA by typing my own practice messages | [Attendance guide](fpga/tang-nano-9k/ATTENDANCE.md) · [Windows launcher](fpga/tang-nano-9k/Test%20Only%20DMA.cmd) · [Python test](fpga/tang-nano-9k/tools/manual_dma.py) |
| Show the actual DMA circuit | [DMA memory write in SystemVerilog](fpga/tang-nano-9k/rtl/compact_room.sv#L173) |
| Test the priority scheduler | [Viva guide](fpga/tang-nano-9k/DMA_SCHEDULER.md) · [Windows launcher](fpga/tang-nano-9k/Show%20DMA%20and%20Scheduler.cmd) · [Scheduler Verilog](fpga/tang-nano-9k/rtl/priority_events.v) |
| Run the scheduler by itself | [Standalone USB scheduler lab](fpga/tang-nano-9k/scheduler-lab/README.md) |
| Test SPI, I²C and USB UART | [Interface guide](fpga/tang-nano-9k/INTERFACES.md) · [Windows launcher](fpga/tang-nano-9k/Show%20SPI%20I2C%20UART%20Demo.cmd) |
| Test only SPI in Gowin IDE | [SPI-only guide](fpga/tang-nano-9k/spi-gowin-lab/START_HERE.md) · [Gowin project and source files](fpga/tang-nano-9k/spi-gowin-lab/) |
| Run the 4×4 array experiments | [Array guide](fpga/tang-nano-9k/CPU_ARRAY.md) · [Windows launcher](fpga/tang-nano-9k/Show%20CPU%20Array%20Demo.cmd) |
| Find the RISC-V code and results | [CPU Verilog](fpga/tang-nano-9k/rtl/room_rv32i.v) · [CPU guide](fpga/tang-nano-9k/ROOM_CPU.md) · [Architecture tests](fpga/tang-nano-9k/verification/arch-test/README.md) |
| Find FPGA images, source, and tests | [Images](fpga/tang-nano-9k/release/) · [Verilog](fpga/tang-nano-9k/rtl/) · [Simulation testbenches](fpga/tang-nano-9k/sim/) · [Gowin project script](fpga/tang-nano-9k/compact.tcl) |
| Start the integrated SoC or restore the original | [Integrated startup and backup guide](fpga/tang-nano-9k/CPU_INTEGRATION.md) · [Windows startup check](fpga/tang-nano-9k/Check%20Integrated%20Startup.cmd) |
| View saved PASS results | [FPGA evidence](fpga/evidence/README.md) |

## Rest of InduSync

| I want to… | Open this |
| --- | --- |
| Find the main ESP32-S3 program | [Classroom firmware](firmware/door_board_v8_2/classync_stage1_v8_2/) |
| Connect the ESP32-S3 and FPGA | [Wiring and first test](fpga/tang-nano-9k/ESP32_SETUP.md) · [ESP32 bench sketch](fpga/tang-nano-9k/firmware/esp32_attendance/) |
| Browse setup and hardware | [Guides](docs/guides/) · [Hardware](hardware/) |
| Find the web app and cloud code | [Laptop website](laptop_website/) · [Cloud setup](cloud/) |
| Find the earlier FPGA projects | [SmartRoom](SmartRoom_Safety_SoC/) · [CLASSYNC EdgeSoC](CLASSYNC_EdgeSoC/) |
| Find the chip-design work | [VLSI](vlsi/) |

The small Tang Nano design has hardware test evidence. The larger CLASSYNC research design has separate simulation results. The ESP32-to-FPGA bench link is ready to wire and still needs a live test with both boards.
