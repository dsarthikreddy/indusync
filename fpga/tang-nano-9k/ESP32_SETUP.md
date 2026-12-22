# Connect the ESP32-S3 and Tang Nano 9K

This is the attendance and watchdog **bench** setup. It uses the
FPGA's external 3.3 V UART. It is for testing with synthetic attendance
events and LEDs. Leave any door actuator disconnected.

## 1. Connect three jumpers

Turn off both boards by removing their USB cables before touching the
headers. Find the **printed pin labels**. GPIO numbers in this table are
the numbers printed on the boards. Use a Tang pin marked **GND** because
the ground header position differs between board revisions.

| ESP32-S3 label | Tang Nano 9K label | Signal |
| --- | --- | --- |
| GND or G | GND | Shared ground |
| 40 | 25 | ESP32 TX to Tang RX |
| 39 | 26 | Tang TX to ESP32 RX |

On both Tang Nano 9K schematic revisions, **25** and **26** are the fifth
and sixth positions on **J5**. On the ESP32, use exposed pins labeled
**40** and **39**. Your classroom firmware assigns these numbers to the
optional flame and door-contact inputs. Those two input slots are disabled
in the checked-in configuration. If those sensors are physically wired
on your unit, disconnect them for this bench setup. Check your exact
ESP32 carrier if either label is absent. Power each board with its own USB
cable and leave the **5V** and **3V3** pins unwired between boards.

[Sipeed 3674 schematic](https://dl.sipeed.com/TANG/Nano%209K/2_Schematic/Tang_nano_9K_3674_schematics.pdf) ·
[Sipeed 3672 schematic](https://dl.sipeed.com/TANG/Nano%209K/2_Schematic/Tang_Nano_9k_3672_Schematic.pdf) ·
[Espressif DevKitC-1 pinout](https://documentation.espressif.com/esp-dev-kits/en/latest/esp32s3/esp32-s3-devkitc-1/user_guide_v1.1.html)

## 2. Start the wired FPGA demo

With the Tang plugged in, close Gowin Programmer and double-click
**Load ESP32 FPGA Demo.cmd**. Wait for **Wired FPGA image loaded**.
The loader uses SRAM. After a Tang power cycle, run the loader again
to use the header UART.

To use the newer included image, double-click **Load Updated ESP32 FPGA Demo.cmd**.
After editing RTL, build with `build-room-cpu.ps1 -Esp32` and load your
local build with `load-esp32-fpga.ps1 -LocalBuild` from PowerShell.

## 3. Upload the test sketch and see the output

Use a spare ESP32-S3 if you want the classroom ESP32 firmware to keep
running on its current board. Uploading the bench sketch replaces the
running sketch on the selected ESP32-S3.

1. Open [esp32_attendance.ino](firmware/esp32_attendance/esp32_attendance.ino)
   in Arduino IDE.
2. Select **Tools → Board → esp32 → ESP32S3 Dev Module**. For the ESP32
   native USB port, set **Tools → USB CDC On Boot → Enabled**. Select
   the **ESP32's** port under **Tools → Port**. COM9 was the Tang Nano
   port during our previous USB-only tests.
3. Click **Upload**. After it finishes, open **Tools → Serial Monitor**,
   choose **115200 baud**, and reset the ESP32 once if you missed the first
   message.
4. Look for **LINK UP**. Type **a** then press Enter for
   **ATTENDANCE COMMITTED #1**. Type **t** then Enter to pause heartbeats.
   Look for **FAILSAFE**, then **NORMAL** after heartbeat traffic returns.
   Type **s** for the current FPGA state or **x** to run the RISC-V array
   probe. With the CPU-controlled array image, expect **ARRAY PASS**.

The sender API is in `firmware/AttendanceLink.h`. It implements packet
framing, CRC checks, alternating heartbeats and attendance acknowledgment.
If a send is uncertain, the sketch reports it without retrying blindly.
The camera and attendance firmware is a separate application. Its callback
has not been switched to the bench sender.

For a reconnect check, establish **NORMAL**, then tap S2 on the Tang Nano
while leaving the ESP32 running. After the FPGA restarts, check for
**NORMAL** with `s`, then send `a` and `x` again. This exercises recovery
when only the FPGA restarts. Use synthetic events. The attendance ring
starts fresh after a reset.

The Gowin wired profile uses RX 25 and TX 26. The live wired test requires
the three jumpers and an ESP32-S3. The normal InduSync ESP32 classroom
application and the bench sketch have separate upload targets.
