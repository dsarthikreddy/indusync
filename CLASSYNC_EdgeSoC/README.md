# IoT-AI EdgeSoC platform (SystemVerilog, simulation-first, no FPGA board needed)
Run: Vivado Tcl Console -> cd <folder> -> source create_project.tcl   (part xc7a100tcsg324-1, free edition)
Simulation sets (Make Active, then Run Behavioral Simulation, type `run all`):
| set | what it proves | checks |
|---|---|---|
| sim_1 | packet engine, scheduler, DMA, Mini-TPU AI, faults, interrupts | 45 |
| sim_room | Smart Room Controller incl. fan/late/full/night/forced door/evacuation | 37 |
| sim_takeover | ESP32 failure detection, FPGA takeover via SPI RC522, recovery, incident log | 34 |
| sim_security | signed commands, replay, secure AI loading, secure boot, tamper, RNG | 31 |
| sim_cpu | RISC-V core self-test, 2-core hash-chain diary, core failure migration | 11 |
| sim_can | CAN building bus: delivery, arbitration, bit errors, retry | 7 |
| sim_links | Ethernet MAC + high-speed link (LCRC, ACK/NAK, replay) | 7 |
| sim_platform | everything together (host CPU, gateway, 3 rooms, OLED, ESP32 crash) | 15 |
Verified with Icarus Verilog 12 (187/187) and Verilator 5 lint (0 warnings). Not yet run in Vivado.
Folders: src = synthesizable RTL | src_fpga_only = real-board-only (ring oscillators) | sim = testbenches + simulation-only
models (RC522, SSD1306, SHA reference) | sw = RISC-V programs | tools = assembler/ISS and generators.
