# SPI only on your Tang Nano 9K

This project uses the exact `spi_master.sv` from InduSync. It sends bytes
out of that SPI block and loops the data back **inside the FPGA**. Use
only the USB cable. The six small user LEDs show the result.

## Open and build in Gowin IDE

1. Extract the whole ZIP if you downloaded it. Open **Gowin IDE**.
2. Click **File → Open Project**. Select **SpiOnly.gprj** in this folder.
   The device is already set to **GW1NR-LV9QN88PC6/I5**.
3. Click **Design** on the left. Expand **Verilog Files** and double-click
   **spi_only.v** to read the complete test code. Open **spi_master.sv**
   to see the original SPI circuit. Both files are already filled in.
   To practice pasting, open the supplied `spi_only.v` in Notepad, copy
   it with **Ctrl+A**, **Ctrl+C**, then select all in the IDE's
   `spi_only.v` tab, paste with **Ctrl+V**, and press **Ctrl+S**.
4. Click **Project → Configuration → Synthesize → General**.
   Set **Verilog Language** to **System Verilog 2017** and set
   **Top Module/Entity** to **spi_only**. Click **Apply → OK**.
5. Click **Process** on the left. Double-click **Synthesize** and wait for
   it to finish. Double-click **Place & Route**. In the bottom output
   pane, look for placement and routing completion and bitstream generation.

## Load into temporary memory

1. Plug in the board and double-click **Program Device** in **Process**.
   If **Cable Setting** appears, choose **Gowin USB Cable** and confirm.
2. In Gowin Programmer, double-click the **Operation** cell in the device
   row. Under **Access Mode**, choose **SRAM Mode**. Under **Operation**,
   choose **SRAM Program**.
3. Click **…** next to **File name**. Open this project's **impl → pnr**
   folder and select the fresh **.fs** file, normally **SpiOnly.fs**.
   The included **release → SpiOnly.fs** is a fallback if you want to use
   the already built image.
4. Click **Save**, then the green **Program/Configure** arrow.
   Wait for **Program succeeded**. The board's power LED can stay on
   throughout. The test does not change flash.

## Watch the board

| Tap **S1** and release | Test byte | Steady user LEDs after PASS |
| --- | --- | --- |
| 1 | `00` | 1 |
| 2 | `FF` | 2 |
| 3 | `A5` | 3 |
| 4 | `5A` | 4 |
| 5 | `81` | 5 |
| 6 | All 256 byte values | 6 |

**All six steady** means all tests passed. **All six flashing** means a
byte returned wrong. Tap **S2** to clear the result and start again.
The IDE output pane says whether the build and download succeeded.
The physical LEDs tell you whether the SPI test passed.

To return to the original InduSync startup image, wait for programming
to finish, unplug USB, wait five seconds, and reconnect. The test image
was loaded into SRAM, so the board starts from its existing flash.

This tests the SPI core's digital data path. An external RFID reader,
chip-select wiring and real signal quality need a separate bench test.
