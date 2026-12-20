import re
import sys
import time

import serial


with serial.Serial("COM9", 115200, timeout=0.2) as uart:
    if "--detect" in sys.argv:
        uart.timeout = 1.5
        print("hello" if uart.read_until(b"Hello\r\n").endswith(b"Hello\r\n") else "classroom")
        raise SystemExit(0)
    raw = bytearray()
    deadline = time.monotonic() + 5
    match = None
    while time.monotonic() < deadline:
        raw.extend(uart.read(128))
        match = re.search(rb"TEST:([0-7])\r\n", raw)
        if match:
            break
    if not match:
        raise SystemExit("No test result arrived from the board.")
    passed = int(match[1])

for index, name in enumerate((
    "-1 is negative and -1 + 1 = 0",
    "0xFFFFFFFF vs 1: unsigned greater, signed less",
    "RAM byte 0x80: LB returns -128, LBU returns 128",
)):
    print(f"{'PASS' if passed & (1 << index) else 'FAIL'} | {name}")
print(f"{passed.bit_count()}/3 passed on Tang Nano 9K")
raise SystemExit(0 if passed == 7 else 1)
