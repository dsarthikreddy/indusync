"""Experiments for the 4x4 systolic array on the Tang Nano 9K.

Copy this file into the tools folder next to terminal.py. Examples:

    python tools/array_lab.py auto probe --low 8 --high 9
    python tools/array_lab.py auto map
    python tools/array_lab.py auto repeat --count 50
    python tools/array_lab.py auto ties
    python tools/array_lab.py auto extremes
    python tools/array_lab.py auto alias
"""

import argparse
import csv
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from terminal import Session, signed_nibble


NAMES = ("normal", "fire", "intruder", "overcrowded")
LETTERS = "NFIO"


def model(low, high):
    grid = []

    for row in range(4):
        cells = []

        for col in range(4):
            total = 0

            for k in range(8):
                a = signed_nibble((low if k % 2 else high) + row + k)
                b = signed_nibble((high if k % 2 else low) - k - col)
                total += a * b

            cells.append(total)

        grid.append(cells)

    return grid


def winners_of(grid):
    return [max(range(4), key=row.__getitem__) for row in grid]


def label_word(winners):
    return 0x434C0100 | sum(w << (2 * i) for i, w in enumerate(winners))


def signed32(value):
    return value - (1 << 32) if value & 0x80000000 else value


def run_once(session, low, high, temp=None):
    second = high if temp is None else temp
    before = session.register(0x60)
    if before >> 16 != 0x4350:
        raise RuntimeError("Load the CPU-controlled array image first")
    if temp is None:
        session.exchange(22, bytes((low, second)))
    else:
        session.exchange(17, bytes((low, second, 0)))
    deadline = time.monotonic() + 0.5
    expected_completion = 0x43500000 | ((before + 1) & 0xffff)
    while session.register(0x60) != expected_completion:
        if time.monotonic() > deadline:
            raise RuntimeError("The CPU did not finish reading the array")
    raw = [session.register(0x40 + i) for i in range(16)]
    digest = 0
    for value in raw:
        digest = (((digest << 1) | (digest >> 31)) & 0xffffffff) ^ value
    if session.register(0x5F) != digest:
        raise RuntimeError("CPU's checksum of its 16 reads does not match USB readback")
    cells = [signed32(value) for value in raw]
    grid = [cells[r * 4:(r + 1) * 4] for r in range(4)]

    return grid, session.register(0x5A)


def is_correct(grid, labels, low, high):
    want = model(low, high)

    return grid == want and labels == label_word(winners_of(want))


def show(grid, labels):
    for r, row in enumerate(grid):
        print(f"  row {r}: {row}  winner = {NAMES[winners_of(grid)[r]]}")

    print(f"  class register 0x5A = 0x{labels:08X}")


def cmd_probe(session, args):
    grid, labels = run_once(session, args.low & 15, args.high & 15, args.temp)
    low, high = args.low & 15, (args.temp if args.temp is not None else args.high) & 15
    print(f"Input: low nibble {low}, high nibble {high}")
    show(grid, labels)
    ok = is_correct(grid, labels, low, high)
    print("RESULT: PASS" if ok else "RESULT: FAIL")

    return 0 if ok else 1


def cmd_map(session, args):
    rows = []
    bad = 0
    seen = set()
    outputs = set()
    label_patterns = set()
    minimum, maximum = 0, 0
    tied_rows = 0
    start = time.monotonic()

    for high in range(16):
        line = []

        for low in range(16):
            grid, labels = run_once(session, low, high)
            ok = is_correct(grid, labels, low, high)
            bad += not ok
            win = winners_of(grid)
            label_patterns.add(tuple(win))
            for row in grid:
                minimum = min(minimum, min(row))
                maximum = max(maximum, max(row))
                tied_rows += row.count(max(row)) > 1
            seen.update(win)
            outputs.add(str(grid))
            line.append(("" if ok else "!") + "".join(LETTERS[w] for w in win))

        rows.append(line)

    print("Label map: columns = low nibble 0..15, rows = high nibble 0..15")
    print("Letters per cell = labels of row 0,1,2,3 (N normal, F fire, I intruder, O overcrowded)")
    print("      " + " ".join(f"{low:>5}" for low in range(16)))

    for high, line in enumerate(rows):
        print(f"{high:>5} " + " ".join(f"{cell:>5}" for cell in line))

    with open("array_map.csv", "w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["high\\low"] + list(range(16)))

        for high, line in enumerate(rows):
            writer.writerow([high] + line)

    print(f"\nWrong results: {bad} of 256   (a ! marks a wrong cell)")
    print(f"Distinct outputs: {len(outputs)}   Labels seen: " + ", ".join(NAMES[i] for i in sorted(seen)))
    print(f"Distinct label patterns: {len(label_patterns)}; tied rows: {tied_rows}; score range: {minimum} to {maximum}")
    print(f"Time: {time.monotonic() - start:.1f} s   Saved array_map.csv")

    return 0 if (bad, len(label_patterns), tied_rows, minimum, maximum, len(seen)) == (0, 43, 85, -280, 152, 4) else 1


def cmd_repeat(session, args):
    first = None
    differences = 0

    for _ in range(args.count):
        grid, labels = run_once(session, args.low & 15, args.high & 15)
        first = first or (grid, labels)
        differences += (grid, labels) != first

    ok = differences == 0 and is_correct(first[0], first[1], args.low & 15, args.high & 15)
    print(f"{args.count} runs of the same input, {differences} different results")
    print("RESULT: PASS" if ok else "RESULT: FAIL")

    return 0 if ok else 1


def cmd_ties(session, args):
    tested = 0
    wrong = 0

    for high in range(16):
        for low in range(16):
            want = model(low, high)
            tied = [i for i, row in enumerate(want) if row.count(max(row)) > 1]

            if not tied:
                continue

            grid, labels = run_once(session, low, high)
            tested += 1
            wrong += not is_correct(grid, labels, low, high)

    print(f"{tested} inputs contain a tied row. Board picked the first column in all but {wrong} of them.")
    print("RESULT: PASS" if wrong == 0 else "RESULT: FAIL")

    return 0 if wrong == 0 else 1


def cmd_extremes(session, args):
    failures = 0

    for low, high in ((0, 0), (7, 7), (8, 8), (15, 15), (7, 8), (8, 7), (15, 0), (0, 15)):
        grid, labels = run_once(session, low, high)
        flat = [v for row in grid for v in row]
        ok = is_correct(grid, labels, low, high)
        failures += not ok
        print(f"low={low:>2} high={high:>2}  min={min(flat):>5} max={max(flat):>5}  {'PASS' if ok else 'FAIL'}")

    return 0 if failures == 0 else 1


def cmd_alias(session, args):
    print("Same array input hidden inside different temperatures (low nibble 9):")
    results = []
    modes = []
    session.exchange(17, bytes((0, 25, 0)))
    for i in range(6):
        session.exchange(16, bytes((i & 1,)))
        time.sleep(0.1)
    session.exchange(19)

    for i, temp in enumerate((9, 25, 41, 57)):
        sent_at = time.monotonic()
        session.exchange(16, bytes((i & 1,)))
        grid, labels = run_once(session, 8, 0, temp)
        results.append((grid, labels))
        print(f"\nTemperature {temp} C")
        show(grid, labels)
        print("  room status:", end=" ")
        modes.append(session.status()[0])
        time.sleep(max(0, 0.1 - (time.monotonic() - sent_at)))

    same = all(item == results[0] for item in results)
    ok = same and modes == [2, 2, 3, 3]
    print("\nRESULT: PASS (same array scores, NORMAL then WARNING)" if ok else "\nRESULT: FAIL")
    return 0 if ok else 1


COMMANDS = {
    "probe": cmd_probe,
    "map": cmd_map,
    "repeat": cmd_repeat,
    "ties": cmd_ties,
    "extremes": cmd_extremes,
    "alias": cmd_alias,
}


def run(session, args):
    session.exchange(18, b"\x01")

    try:
        if args.action == "all":
            failed = False
            for name, command in COMMANDS.items():
                print(f"\n--- {name} ---", flush=True)
                failed |= bool(command(session, args))
            print("ALL SIX EXPERIMENTS PASSED" if not failed else "ARRAY EXPERIMENT FAILED")
            return int(failed)
        return COMMANDS[args.action](session, args)
    finally:
        session.exchange(18, b"\x00")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port")
    parser.add_argument("action", choices=sorted([*COMMANDS, "all"]))
    parser.add_argument("--low", type=int, default=8)
    parser.add_argument("--high", type=int, default=9)
    parser.add_argument("--temp", type=int)
    parser.add_argument("--count", type=int, default=50)
    args = parser.parse_args()
    if args.count < 1:
        parser.error("--count must be at least 1")

    import serial

    if args.port.lower() == "auto":
        from serial.tools import list_ports

        ports = [p.device for p in list_ports.comports() if (p.vid, p.pid) == (0x0403, 0x6010)]

        if len(ports) != 1:
            parser.error("Expected one Tang Nano USB serial port. Give the COM number.")

        args.port = ports[0]

    with serial.Serial(args.port, 115200, timeout=0.06, write_timeout=0.25) as port:
        port.reset_input_buffer()
        return run(Session(port), args)


if __name__ == "__main__":
    sys.exit(main())
