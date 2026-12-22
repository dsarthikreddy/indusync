"""Load signed INT4 matrices into the CPU-controlled Tang Nano array."""
import argparse
import json
import time

from array_lab import label_word, signed32, winners_of
from dma_priority import check, open_uart, port_name
from terminal import Session

EXAMPLE_A = [[1, 2, 0, 0], [-3, 0, 1, 0], [0, 0, 0, 0], [1, -1, 1, -1]]
EXAMPLE_B = [[2, 0, 0, -1], [0, 3, 0, 1], [0, 0, -4, 1], [2, 2, 2, 2]]


def pack(matrix):
    check(isinstance(matrix, list) and len(matrix) == 4 and
          all(isinstance(row, list) and len(row) == 4 for row in matrix),
          "Each matrix must have four rows and four columns")
    flat = [cell for row in matrix for cell in row]
    check(all(type(cell) is int and -8 <= cell <= 7 for cell in flat),
          "Use whole numbers from -8 through 7")
    return bytes(((flat[i] & 15) << 4) | (flat[i + 1] & 15) for i in range(0, 16, 2))


def multiply(a, b):
    return [[sum(a[row][k] * b[k][col] for k in range(4))
             for col in range(4)] for row in range(4)]


def probe(s, a, b):
    packed_a, packed_b = pack(a), pack(b)
    check(s.register(0x64) >> 16 == 0x4d58, "Load the matrix-and-journal test image in SRAM")
    before = s.register(0x60)
    s.exchange(23, packed_a)
    s.exchange(24, packed_b)
    deadline = time.monotonic() + 1
    expect_done = 0x43500000 | ((before + 1) & 0xffff)
    while s.register(0x60) != expect_done:
        check(time.monotonic() < deadline, "CPU did not finish matrix multiplication")
    scores = [s.register(0x40 + i) for i in range(16)]
    digest = 0
    for score in scores:
        digest = (((digest << 1) | (digest >> 31)) & 0xffffffff) ^ score
    check(s.register(0x5f) == digest, "CPU score checksum mismatch")
    out = [[signed32(scores[4*r+c]) for c in range(4)] for r in range(4)]
    check(out == multiply(a, b), f"FPGA matrix differs from Python: {out}")
    check(s.register(0x5a) == label_word(winners_of(out)), "FPGA row winner mismatch")
    top = sorted(out[0], reverse=True)
    check(s.register(0x63) == top[0] - top[1], "CPU score gap mismatch")
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", default="auto")
    parser.add_argument("--matrices", type=argparse.FileType("r", encoding="utf-8"),
                        help="JSON file with keys A and B")
    args = parser.parse_args()
    data = json.load(args.matrices) if args.matrices else {"A": EXAMPLE_A, "B": EXAMPLE_B}
    with open_uart(port_name(args.port)) as uart:
        session = Session(uart)
        session.exchange(18, b"\x01")
        try:
            result = probe(session, data["A"], data["B"])
        finally:
            session.exchange(18, b"\x00")
    for row in result:
        print(row)
    print("PASS: all 16 matrix values, CPU checksum, winner and score gap matched.")


if __name__ == "__main__":
    main()
