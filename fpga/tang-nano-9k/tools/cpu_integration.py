"""Verify the programmable CPU's peripheral connections on the Tang Nano."""
import argparse
import time

from array_lab import is_correct, model, run_once
from attendance_demo import GENESIS, calculate_tag, read_record
from dma_priority import check, open_uart, port_name
from terminal import Session


def wait_for(read, predicate, name):
    deadline = time.monotonic() + 0.5
    while time.monotonic() < deadline:
        value = read()
        if predicate(value):
            return value
    raise RuntimeError(f"Timed out waiting for {name}")


def exercise(s):
    check(s.register(0x60) >> 16 == 0x4350, "CPU-array image is missing")
    s.exchange(18, b"\x01")
    try:
        for value in (0x00, 0x55, 0xA5, 0xFF, 0xFF):
            s.exchange(17, bytes((value, 25, 0)))
            wait_for(lambda: s.register(0x61),
                     lambda word: (word >> 18) & 0x1f == 3, "CPU bus flags")
            check(s.register(0x56) == 0x63, "CPU and UART see different bus results")
        print("PASS RISC-V launched SPI and I2C loopbacks and read their status")

        for low, high in ((11, 6), (3, 12), (0, 0), (15, 15), (5, 0)):
            grid, labels = run_once(s, low, high)
            check(is_correct(grid, labels, low, high), "Array vector mismatch")
            scores = sorted(model(low, high)[0], reverse=True)
            gap = s.register(0x63)
            check(gap == scores[0] - scores[1], "CPU score gap mismatch")
            print(f"PASS seed ({low},{high}) | row 0 best-minus-next score = {gap}")

        # Bench emergency keeps the actual independent emergency path active.
        s.exchange(17, b"\x10\x19\x00")
        health = wait_for(lambda: s.register(0x61),
                          lambda word: (word >> 14) & 7 == 4, "CPU emergency snapshot")
        check((health >> 6) & 0x19 == 0x19, "CPU did not see emergency and logical egress")
        count = int.from_bytes(s.exchange(3), "little")
        check(count == health & 63 and count > 0, "CPU did not see scheduler queue depth")
        print(f"PASS CPU sees room emergency and {count} queued events")

        event = b"CPU-DEMO"
        check(s.register(0x5D) == 0, "Fresh SRAM load required for attendance")
        wait_for(lambda: s.register(0x5E), lambda word: word & 1, "attendance ready")
        s.exchange(21, event)
        wait_for(lambda: s.register(0x62), lambda seq: seq == 1, "CPU DMA count")
        record = read_record(s, 1)
        check(record["event"] == event.hex() and
              record["hmac"] == calculate_tag(1, event, GENESIS).hex(),
              "Attendance record did not match")
        print("PASS RISC-V read the committed DMA count and attendance readback matched")
    finally:
        s.exchange(18, b"\x00")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", default="auto")
    parser.add_argument("--startup", action="store_true",
                        help="Identify the integrated build and run a quick array-only check.")
    args = parser.parse_args()
    with open_uart(port_name(args.port)) as uart:
        session = Session(uart)
        if args.startup:
            check(session.register(0) == 0x53524f4d, "Classroom USB ID does not match")
            check(session.register(0x5b) >> 16 == 0x5256, "CPU signature does not match")
            initial = session.register(0x5b)
            wait_for(lambda: session.register(0x61), lambda word: word != 0, "integrated CPU status")
            deadline = time.monotonic() + 1.5
            while True:
                current = session.register(0x5b)
                check(not current & 2, "CPU halted")
                if (current >> 8 & 255) != (initial >> 8 & 255):
                    break
                check(time.monotonic() < deadline, "CPU LED did not toggle")
            session.exchange(18, b"\x01")
            try:
                grid, labels = run_once(session, 11, 6)
                check(is_correct(grid, labels, 11, 6), "Startup array scores or labels differ")
                check(session.register(0x63) == 16, "CPU score gap does not match")
            finally:
                session.exchange(18, b"\x00")
            print("PASS integrated image, CPU LED, 16 array scores, and score gap 16")
            return
        exercise(session)
    print("PASS integrated CPU, buses, array, scheduler and DMA")


if __name__ == "__main__":
    main()
