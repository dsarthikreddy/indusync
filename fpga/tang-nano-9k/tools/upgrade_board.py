"""Check programmable matrices and a durable attendance session over USB."""
import argparse
import random
import uuid
from contextlib import closing
from pathlib import Path

from array_lab import is_correct, run_once
from array_matrix import EXAMPLE_A, EXAMPLE_B, probe
from attendance_vault import (append, check_checkpoint, connect, drain_room,
                              reconcile, save_checkpoint, secret_for, start,
                              verify, wait_until)
from dma_priority import check, open_uart, port_name
from terminal import Session


def expect_busy(operation):
    try:
        operation()
    except ValueError as error:
        if str(error) == "FPGA returned NAK reason 05":
            return
        raise
    raise RuntimeError("Expected hardware to refuse the operation")


def check_array(s):
    check(s.register(0x65) == 1024 and s.register(0x5b) & 4,
          "CPU did not execute a program beyond its old ROM limit")
    print("PASS 1,024-byte ROM: CPU ran the probe at address 0x200")
    cases = [(EXAMPLE_A, EXAMPLE_B), ([[-8]*4 for _ in range(4)], [[-8]*4 for _ in range(4)])]
    rng = random.Random(754)
    for _ in range(16):
        a, b = ([[rng.randrange(-8, 8) for _ in range(4)] for _ in range(4)]
                for _ in range(2))
        cases.append((a, b))
    for a, b in cases:
        probe(s, a, b)
    for low, high in ((11, 6), (5, 0), (15, 15)):
        grid, labels = run_once(s, low, high)
        check(is_correct(grid, labels, low, high), "Legacy array mode changed")
    print(f"PASS {len(cases)} programmable matrices, signed extremes and legacy scores")


def check_journal(s, db):
    ident, key = start(s, db)
    check(secret_for(db, ident) == key, "Windows key storage did not round trip")
    expect_busy(lambda: s.exchange(25, b"TESTONLY"))

    # Leave one record unacknowledged, as if the host stopped before saving.
    first = b"ROOM0001"
    with db:
        db.execute("INSERT INTO records VALUES (?,?,?,NULL)", (ident, 1, first))
    s.exchange(21, first)
    wait_until(s, lambda: s.register(0x5d) == 1, "First record missing")
    expect_busy(lambda: s.exchange(21, b"ROOM0002"))
    expect_busy(lambda: s.exchange(27, (2).to_bytes(4, "big")))
    return ident


def run(port, path):
    with closing(connect(path)) as db, open_uart(port) as uart:
        s = Session(uart)
        s.exchange(18, b"\x01")
        try:
            check_array(s)
            ident = check_journal(s, db)
        finally:
            s.exchange(18, b"\x00")

    # Both the file and serial connection are reopened before recovery.
    with closing(connect(path)) as db, open_uart(port) as uart:
        key = secret_for(db, ident)
        last, previous = verify(db, ident, key)
        check(last == 0, "Pending record was not saved as an intention")
        s = Session(uart)
        s.exchange(18, b"\x01")
        try:
            last, previous = reconcile(s, db, ident, key, last, previous)
            check(last == 1, "Reopen did not recover the first attendance record")
            for number in range(2, 9):
                last, previous = append(s, db, ident, key, last, previous,
                                        f"ROOM{number:04}".encode("ascii"))
            check(verify(db, ident, key)[0] == 8, "Journal verification failed")
            print("PASS eight protected attendance records survived reopen and ring reuse")
            print("PASS FPGA refused overwrite and rejected the wrong acknowledgment")

            for _ in range(42):
                wait_until(s, lambda: not s.register(0x64) & 2, "Room CPU still busy")
                s.exchange(17, b"\x00\x19\x00")
            first = s.exchange(28)
            expect_busy(lambda: s.exchange(29, bytes([first[0] ^ 1]) + first[1:]))
            count, dropped = drain_room(s, db, ident)
            check(count == 32 and dropped > 0, "Expected a full queue and a visible overwrite count")
            print(f"PASS saved {count} room events before popping; {dropped} earlier overwrites were counted")
        finally:
            s.exchange(18, b"\x00")
    return ident


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", default="auto")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    path = args.output / f"synthetic-{uuid.uuid4().hex}.sqlite3"
    ident = run(port_name(args.port), path)
    with closing(connect(path)) as db:
        count, head = verify(db, ident, secret_for(db, ident))
        check(count == 8, "Saved archive did not verify")
        checkpoint = path.with_suffix(".checkpoint")
        save_checkpoint(checkpoint, ident, count, head)
        check_checkpoint(db, checkpoint, ident, count)
        try:
            check_checkpoint(db, checkpoint, ident, count - 1)
        except RuntimeError as error:
            check(str(error) == "Journal ends before the saved checkpoint", "Unexpected checkpoint error")
        else:
            raise RuntimeError("Checkpoint accepted a shorter journal")
        print("PASS independent checkpoint matches the journal and detects truncation")
    print("ALL UPGRADE BOARD TESTS PASSED")


if __name__ == "__main__":
    main()
