# CLASSYNC 4.0 — "SARTHIK Room" smart door, attendance and cloud monitoring

**New here? Open [Start here](START_HERE.md)** for direct links to each
demo, the complete source folders, and the saved PASS results.

ESP32-S3 door board (RFID + on-board face recognition + signed visitor QR passes + Bluetooth phone key) that keeps
working offline, with a 24/7 Firebase website, Google Sheet records and e-mail, Telegram alerts, ThingSpeak graphs,
Blynk panel, n8n reports, Sentry and UptimeRobot monitoring, plus a laptop CCTV cross-check website.
VLSI part: 2.4 GHz and 13.56 MHz CMOS LNAs and a 4-bit R-2R DAC (Cadence Virtuoso).
Start with CLAUDE.md (status, decisions, next steps) and docs/guides/.

## Tang Nano 9K FPGA

The FPGA demo has its own source, ready-to-flash image, and USB tests.
Start with the [FPGA and C beginner guide](fpga/README.md).
The ESP32-S3 door-board code is in [firmware](firmware/).
