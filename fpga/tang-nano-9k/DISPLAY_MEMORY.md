# Display and memory build

The current startup image is kept in embedded flash. This lab uses
temporary SRAM configuration and restores the startup release at the end.

The USB image passed routed timing and used **8,352 of 8,640 logic
resources**. The strict project cap allows **247** more resources.
The board passed the existing room checks, 18 programmable matrix tests,
all eight scheduler event types, 64 DMA record transfers, and the new
dashboard and SRAM checks. See `build/dashboard-usb/board.txt` and
`build/dashboard-usb/regression/result.txt`.

## USB dashboard

1. In File Explorer, open **InduSync → fpga → tang-nano-9k**.
   Keep the USB cable connected and close serial viewers.
2. Double-click **Check Dashboard and Memory.cmd**. The test temporarily
   loads the bundled USB image, checks the room, array,
   journal, display and memory, then restores the classroom demo.
3. Open **build → dashboard-usb → Dashboard.html**. The colored tiles
   came from the FPGA. The browser enlarges the saved 8×8 RGB tile map.
   The top stripe is the accent. The middle bars show the room mode.
   The bottom lights represent SPI, I²C, the array, and journal readiness.

To try a different accent, first load the USB dashboard image in SRAM.
The test launcher above automatically restores the classroom demo when it
finishes, so run these commands from the project folder for manual use:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram -Bitstream release/indusync-dashboard-usb.fs
python tools\dashboard_settings.py build\my-dashboard.json --set cyan
python tools\show_dashboard.py build\my-dashboard.html
```

Run `python tools\dashboard_settings.py build\my-dashboard.json` after a
reset to reapply the saved value. The accent changes only the dashboard stripe. It does not
change emergency or warning colors or any room output.
Restore the classroom demo with
`powershell -NoProfile -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram -Integrated`.

## HDMI preview

Gowin built the independent HDMI preview at **111 logic resources**.
It shows the normal screen and switches to the emergency screen while
S1 is held. The output was checked in simulation. A monitor is needed to
verify the picture.

To try the preview, plug a monitor into the board's HDMI port, select its
HDMI input, then run the following in PowerShell in the project folder.
The second command restores the classroom demo over the same cable.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram -Bitstream release/indusync-hdmi-preview.fs
# After the monitor test, restore the classroom demo.
powershell -NoProfile -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram -Integrated
```

The preview source can also be rebuilt with Gowin's `gw_sh.exe` and
`build-dashboard-preview.tcl`.

## Integrated HDMI build

The experimental profile is built with
`powershell -NoProfile -ExecutionPolicy Bypass -File .\build-room-cpu.ps1 -Hdmi`.
The integrated HDMI profile has yet to pass Gowin routing. The RTL
generates a **720×480** video-only 2D dashboard with
a fixed ROOM title, status bars, and four indicators. It draws from a
small snapshot of the RISC-V status while pixels are scanned out. It
uses an eight-color palette and no full-screen framebuffer.

Only use `test-upgrade-board.ps1 -Dashboard` after the HDMI profile
passes routing and timing. The test checks the PLL and frame signal over
USB. A monitor and HDMI cable are required to check the picture.

## What the memory does

| Resource | Project use |
| --- | --- |
| Boot ROM | The existing 1,024-byte instruction ROM starts the RISC-V firmware. |
| Scratch SRAM | Expanded to 128 bytes. At startup the CPU checks that the second half is reachable and does not alias the first. |
| Display snapshot | A small hardware buffer passes current CPU status to video at a frame boundary. It is not a general CPU cache. |
| Embedded flash | Stores your verified power-on image. These tests use SRAM configuration. |
| Persistent settings | The laptop atomically saves the accent in JSON and can reapply it over USB. Attendance still uses its separate SQLite journal. |
| External memory | PSRAM, an external framebuffer, and LPDDR5X need separate controllers and board validation. The HDMI candidate uses no external RAM. |

The board has onboard PSRAM and SPI flash. The project does not write to
the external flash, add an EEPROM controller, or implement a system cache.
See the [Sipeed board specification](https://wiki.sipeed.com/hardware/en/tang/Tang-Nano-9K/Nano-9K.html)
and the [Gowin serializer documentation](https://cdn.gowinsemi.com.cn/UG289E.pdf#page=91).
