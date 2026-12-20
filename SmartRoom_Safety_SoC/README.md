# SmartRoom Safety SoC

Standalone bench prototype for Tang Nano 9K, GW1NR-LV9QN88PC6/I5, 27 MHz.
Open `build_c.gprj` for the safety prototype. Build B serves framed read-only
diagnostics. Build A echoes raw bytes for USB UART troubleshooting.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\test.ps1
```

The combined runner is `python run_all.py`. Reports remain in the project
build directories. For a new checkout, the serial terminal dependency can be
installed locally with `python -m pip install --target build/python-packages pyserial==3.5`.

See [project status](PROJECT_STATUS.md), [hardware test](HARDWARE_TEST_GUIDE.md),
[verification](VERIFICATION_REPORT.md), and [resume instructions](CODEX_HANDOFF.md).
The previous power-cycle-tested demo is preserved in [baseline](baseline).
