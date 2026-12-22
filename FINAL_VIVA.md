# CLASSYNC final viva

For the current Tang Nano and RISC-V demonstrations, use the
[project file guide](START_HERE.md) and [saved FPGA results](fpga/evidence/README.md).
The notes below describe the older standalone safety build and larger
CLASSYNC research design.

## Opening explanation

“My project is a secure, fault-tolerant smart-room SoC. I demonstrate the
safety controller on a Tang Nano 9K using USB, buttons and LEDs. The full
architecture runs in Vivado simulation. It adds two RISC-V cores for the
event diary and a separate 4×4 systolic accelerator for room classification.
The safety controller can respond to a physical button even if communication
stops.”

## Which block does what?

| Block | Purpose |
| --- | --- |
| Two simplified RV32I cores | Keep a tamper-evident, hash-linked event diary. The CPU tests include continuing on one core after a simulated fault. |
| 4×4 Mini-TPU | Sixteen processing elements multiply and accumulate signed 8-bit inputs into 32-bit results. Four samples with eight features each are scored against four classes. |
| Room safety controller | Produces logical door, fan, lights, egress and emergency signals. The demo uses the FPGA’s buttons and LEDs instead of real actuators. |
| Watchdog and takeover | Build C enters fail-safe when its heartbeat stops. The separate full SoC simulation also exercises device takeover and recovery. |
| Security | HMAC checks commands, a counter rejects replay, and a fingerprint checks the built-in AI model. This model check is separate from authenticating the FPGA bitstream. |
| Interfaces | SPI RFID, I²C OLED, CAN, Ethernet MAC and replay-link behaviors are modeled in the full simulation. The replay link carries simulated symbols. |

The full top instantiates both `cpu_cluster` and `mini_tpu`. The two CPUs
run the diary. The Mini-TPU is separate hardware and performs the AI
calculation independently. The CPU cores are not inside the 4×4 array.

## Live demonstration

1. Plug in the Tang Nano and close Gowin Programmer. Leave the header pins unwired.
2. In `SmartRoom_Safety_SoC`, double-click **Show Board Demo.cmd**. Show the
   ID `0x53524F4D`, then point out NORMAL, the temperature warning, the door
   opening and closing, and FAILSAFE after the heartbeat stops.
3. Hold **S1** for about three seconds and release it. LED5 indicates
   Emergency. Tap **S2** to reset the bench logic.
4. Open the saved simulation evidence under `CLASSYNC_EdgeSoC/build/evidence`.
   Run **Run EdgeSoC Tests.cmd** when there is time for a live simulation.

## Numbers and limits

- Full EdgeSoC simulation: **187/187 assertions (100%)**, **8/8 suites**.
- Standalone A/B/C: **984/984 XSim assertions (100%)**, **3/3 Gowin builds**.
- Build C board acceptance: **8/8 checks**, covering the ID, heartbeat,
  simulated entry, timed closing, timeout, S1 emergency, recovery and S2.
- Gowin mapped the full design to **36,537 logic resources**. The Tang Nano
  9K has **8,640**. Full hardware deployment needs a larger FPGA or a
  substantially smaller architecture. The ESP32 sender compiled, but the
  physical ESP32 connection, transceivers and actuator interlock were not tested.

These percentages apply to the listed checks. They do not estimate overall
classroom deployment progress or formal coverage.
