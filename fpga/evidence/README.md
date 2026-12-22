# Tang Nano 9K test results

These are saved results. Windows launchers create fresh results in the local `build` folders.

| Test | Evidence |
| --- | --- |
| 8,352-logic USB dashboard image | [Board results](dashboard-tests.txt) · [FPGA-generated dashboard](dashboard.html) |
| Integrated 7,574-logic image from embedded flash | [Flash and USB power-cycle results](integrated-startup.txt) · [Integrated SRAM regression](integrated-regression.txt) |
| Original classroom image after power cycle | [PASS image](classroom-cold-boot.png) · [Text output](classroom-cold-boot.txt) |
| Six CPU-controlled array experiments | [PASS image](cpu-array-pass.png) · [Latest regression](array-regression.txt) · [256-input map](array_map.csv) |
| DMA and priority scheduler | [Board output](dma-scheduler.txt) · [DMA records](dma.csv) · [Event order](events.csv) · [Simulation](dma-scheduler-sim.txt) |
| Updated SPI, I²C and USB UART | [Board output](interfaces.txt) · [256-byte results](interface-bytes.csv) · [Simulation](interface-sim.txt) |
| Original classroom return after regression | [Board output](classroom-restored.txt) |
| Updated ESP32-S3 bench sketch | [Compile results](esp32-compile.txt). The wired test still requires both boards. |

The two PASS images are pictures of saved test output. Attendance records and room inputs used for the reports are synthetic. The SPI and I²C board tests used internal loopbacks.
