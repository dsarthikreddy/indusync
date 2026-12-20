import argparse

import serial
from terminal import Session

parser = argparse.ArgumentParser(description="Read the Tang Nano instruction test.")
parser.add_argument("port", help="For example COM9")
args = parser.parse_args()

names = ("ADD", "SUB", "AND", "OR", "SHIFT", "STORE", "LOAD", "BRANCH", "JUMP", "x0 stays zero")
with serial.Serial(args.port, 115200, timeout=0.06, write_timeout=0.25) as uart:
    value = Session(uart).register(0x5C)

if value >> 10 != 1:
    raise SystemExit(f"Practice image result missing. Read 0x{value:08X}.")
for i, name in enumerate(names):
    print(f"{'PASS' if value & (1 << i) else 'FAIL'}  {name}")
count = (value & 1023).bit_count()
print(f"{count}/10 passed")
raise SystemExit(count != 10)
