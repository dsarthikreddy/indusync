# Verification

| Local XSim suite | Passing assertions |
| --- | ---: |
| FIFO and event scheduler | 230 |
| Build A raw echo | 96 |
| Build B framed, read-only | 69 |
| Build C end-to-end UART | 589 |
| Total | 984 |

The UART count includes framing and CRC assertions on each response. It does
not count 589 separate scenarios. The selected Build C waveform is
`build/sim/tb_uart/safety.vcd`.

- [Baseline cold boot log](baseline/cold-boot-test.log) records COM9 startup and
  a 1.98–2.13 s watchdog timeout after a physical power cycle. The Programmer
  had reported an embedded-flash readback error. The successful independent
  boot confirmed persistence.
- The A/B/C regression runner checks suite completion using simulator output.
  The FIFO uses a deterministic input sequence. The UART test exercises
  framing on the wire using accelerated timing, including CRC rejection,
  partial frame recovery, injection gating, lockout of invalid sensor values,
  entry and door timing, hazards, watchdog loss, local fire and reset.
- XSim compiles and runs from Windows. Gowin independently synthesizes the
  Verilog and routes each production-clock build. The installed tool search
  did not locate Verilator, Icarus, or Yosys.
- The A/B/C simulation uses accelerated parameters. Physical UART behavior,
  fitted S2 reset behavior, contention scenarios, and later board integration
  require their own hardware or expanded simulation checks.

Run `python run_all.py` and see `build/sim/*/result.log` for actual test counts.
