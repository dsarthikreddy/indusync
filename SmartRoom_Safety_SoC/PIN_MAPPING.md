# Tang Nano 9K pins

| Signal | Pin | Electrical behavior |
| --- | ---: | --- |
| Clock | 52 | 27 MHz, 3.3 V |
| S1 exit and fire | 4 | Active low, 1.8 V |
| S2 reset | 3 | Active low, 1.8 V |
| FPGA USB UART TX | 17 | 3.3 V |
| FPGA USB UART RX | 18 | 3.3 V |
| LED1–LED6 | 10, 11, 13, 14, 15, 16 | Active low, 1.8 V |

Gowin routed these constraints with the dedicated JTAG settings and the default
DONE setting. S1 at FPGA pin 4 worked on this board in the baseline test. The
schematic retains legacy S1/S2 signal names. Use the switch designator and
verified behavior to interpret them. [Sipeed schematic](https://dl.sipeed.com/TANG/Nano%209K/2_Schematic/Tang_nano_9K_3674_schematics.pdf#page=2)
