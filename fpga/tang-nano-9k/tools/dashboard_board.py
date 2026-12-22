"""Verify the dashboard clock and persistent laptop settings over USB."""
import argparse
import time
from pathlib import Path

from dashboard_settings import PALETTE, apply, load, save
from dma_priority import check, open_uart, port_name
from terminal import MODES, Session
from show_dashboard import read_rows, write_page


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", default="auto")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--expect-hdmi", action="store_true")
    args = parser.parse_args()
    with open_uart(port_name(args.port)) as uart:
        s = Session(uart)
        check(s.register(0x65) == 1024 and s.register(0x66) == 128,
              "Wrong ROM or scratch RAM size")
        check(s.register(0x5b) & 0xc == 0xc, "CPU boot ROM or SRAM test failed")
        print("PASS CPU executed its extended-ROM probe and read both SRAM banks")

        if args.expect_hdmi:
            observed = set()
            deadline = time.monotonic() + 1
            while time.monotonic() < deadline and len(observed) < 2:
                status = s.register(0x68)
                if status & 2:
                    observed.add(status & 1)
            check(observed == {0, 1}, "HDMI PLL did not lock and report frame activity")
            print("PASS onboard video PLL locked and FPGA raster produced frames")

        path = args.output / "dashboard-test-settings.json"
        apply(s, "magenta")
        save(path, "magenta")
        apply(s, "blue")
        apply(s, load(path))
        check(s.register(0x67) == PALETTE["magenta"], "Restored settings did not match")
        rows = read_rows(s)
        check(rows[1] == sum(PALETTE["magenta"] << (3*n) for n in range(1, 7)),
              "The hardware-rendered accent stripe did not match")
        write_page(args.output / "Dashboard.html", rows, MODES[s.register(2) & 7])
        print("PASS saved dashboard settings on disk and reapplied them over USB")
        print("PASS FPGA rendered the expected accent into the USB dashboard")
        print("PASS display and memory checks")


if __name__ == "__main__":
    main()
