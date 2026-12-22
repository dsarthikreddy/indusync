"""Journal synthetic attendance before acknowledging it to the FPGA."""
import argparse
import ctypes
import hmac
import os
import secrets
import sqlite3
import time
import uuid
from contextlib import closing
from pathlib import Path
from ctypes import wintypes

from attendance_demo import GENESIS, read_record
from dma_priority import check, open_uart, port_name
from terminal import Session

SCHEMA = """
CREATE TABLE IF NOT EXISTS sessions (
    id TEXT PRIMARY KEY, protected_key BLOB NOT NULL, initialized INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS records (
    session TEXT NOT NULL REFERENCES sessions(id), seq INTEGER NOT NULL,
    message BLOB NOT NULL, tag BLOB, PRIMARY KEY(session, seq)
);
CREATE TABLE IF NOT EXISTS room_events (
    id INTEGER PRIMARY KEY, session TEXT NOT NULL REFERENCES sessions(id),
    board_ms INTEGER NOT NULL, data BLOB NOT NULL
);
CREATE TABLE IF NOT EXISTS overflow_samples (
    id INTEGER PRIMARY KEY, session TEXT NOT NULL REFERENCES sessions(id),
    dropped INTEGER NOT NULL
);
"""


class Blob(ctypes.Structure):
    _fields_ = [("size", wintypes.DWORD), ("data", ctypes.POINTER(ctypes.c_ubyte))]


def dpapi(secret, protect):
    """Windows current-user protection. Do not log either key value."""
    api = ctypes.WinDLL("crypt32", use_last_error=True)
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    memory = (ctypes.c_ubyte * len(secret)).from_buffer_copy(secret)
    src, dst = Blob(len(secret), memory), Blob()
    function = api.CryptProtectData if protect else api.CryptUnprotectData
    function.argtypes = (ctypes.POINTER(Blob), wintypes.LPWSTR if protect else ctypes.c_void_p,
                         ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                         wintypes.DWORD, ctypes.POINTER(Blob))
    function.restype = wintypes.BOOL
    kernel.LocalFree.argtypes = (ctypes.c_void_p,)
    kernel.LocalFree.restype = ctypes.c_void_p
    try:
        if not function(ctypes.byref(src), None, None, None, None, 1, ctypes.byref(dst)):
            raise ctypes.WinError(ctypes.get_last_error())
        return ctypes.string_at(dst.data, dst.size)
    finally:
        ctypes.memset(memory, 0, len(memory))
        if dst.data:
            ctypes.memset(dst.data, 0, dst.size)
            kernel.LocalFree(dst.data)


def connect(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(path)
    db.execute("PRAGMA foreign_keys=ON")
    db.execute("PRAGMA journal_mode=DELETE")
    db.execute("PRAGMA synchronous=EXTRA")
    db.executescript(SCHEMA)
    return db


def tag_for(key, number, message, previous):
    return hmac.digest(key, b"A" + number.to_bytes(4, "big") + message + previous, "sha256")


def verify(db, ident, key):
    previous = GENESIS
    last = 0
    for number, message, tag in db.execute(
            "SELECT seq,message,tag FROM records WHERE session=? AND tag IS NOT NULL ORDER BY seq",
            (ident,)):
        check(number == last + 1, f"Missing record at sequence {last + 1}")
        expected = tag_for(key, number, message, previous)
        check(hmac.compare_digest(expected, tag), f"Wrong tag at sequence {number}")
        previous, last = tag, number
    return last, previous


def wait_until(s, predicate, message):
    deadline = time.monotonic() + 0.7
    while time.monotonic() < deadline:
        if predicate():
            return
    raise RuntimeError(message)


def start(s, db):
    flags = s.register(0x64)
    check(flags >> 16 == 0x4d58 and not flags & 0x3c and s.register(0x5d) == 0,
          "Load fresh upgrade SRAM before starting a new journal")
    ident, key = uuid.uuid4().hex, secrets.token_bytes(16)
    with db:
        db.execute("INSERT INTO sessions VALUES (?,?,0)", (ident, dpapi(key, True)))
    for chunk in (key[:8], key[8:]):
        s.exchange(25, chunk)
    s.exchange(26)
    check(s.register(0x64) & 4, "FPGA did not activate its session key")
    with db:
        db.execute("UPDATE sessions SET initialized=1 WHERE id=?", (ident,))
    return ident, key


def secret_for(db, ident):
    row = db.execute("SELECT protected_key,initialized FROM sessions WHERE id=?", (ident,)).fetchone()
    check(row is not None and row[1], "No initialized session with this ID")
    return dpapi(row[0], False)


def save_checkpoint(path, ident, count, head):
    raw = bytes.fromhex(ident) + count.to_bytes(4, "big") + head
    with path.open("xb") as target:
        target.write(dpapi(raw, True))
        target.flush()
        os.fsync(target.fileno())


def check_checkpoint(db, path, ident, count):
    raw = dpapi(path.read_bytes(), False)
    check(len(raw) == 52 and raw[:16].hex() == ident, "Checkpoint belongs to another session")
    saved_count = int.from_bytes(raw[16:20], "big")
    check(count >= saved_count, "Journal ends before the saved checkpoint")
    saved_head = GENESIS
    if saved_count:
        row = db.execute("SELECT tag FROM records WHERE session=? AND seq=?",
                         (ident, saved_count)).fetchone()
        check(row is not None and row[0] is not None, "Checkpoint record is missing")
        saved_head = row[0]
    check(hmac.compare_digest(saved_head, raw[20:]), "Journal differs from the saved checkpoint")


def reconcile(s, db, ident, key, last, previous):
    flags = s.register(0x64)
    check(flags & 4, "FPGA session ended. Keep the journal and start a new session.")
    count = s.register(0x5d)
    pending = db.execute("SELECT seq,message FROM records WHERE session=? AND tag IS NULL",
                         (ident,)).fetchall()
    check(len(pending) <= 1, "Journal contains multiple unresolved intentions")
    if pending:
        number, message = pending[0]
        check(number == last + 1, "Journal pending sequence gap")
        if count == last:
            raise RuntimeError("An earlier submission has not committed. Keep the pending row and reconcile before sending again.")
        check(count == number and flags & 8, "FPGA and pending journal disagree")
        record = read_record(s, number)
        expected = tag_for(key, number, message, previous)
        check(record["event"] == message.hex() and hmac.compare_digest(record["hmac"], expected.hex()),
              "FPGA event or integrity tag differs from the journal")
        with db:
            db.execute("UPDATE records SET tag=? WHERE session=? AND seq=?", (expected, ident, number))
        last, previous = number, expected
    check(count == last, "The board sequence is not part of this journal")
    if count:
        # A digest check prevents acknowledging a different live session with the same count.
        record = read_record(s, count)
        check(hmac.compare_digest(record["hmac"], previous.hex()), "Board session tag does not match")
    if flags & 8:
        check(count > 0, "Unexpected acknowledgment request")
        s.exchange(27, count.to_bytes(4, "big"))
        check(not s.register(0x64) & 8, "FPGA did not clear the acknowledged record")
    return last, previous


def append(s, db, ident, key, last, previous, message):
    check(len(message) == 8, "Attendance messages must be eight bytes")
    wait_until(s, lambda: s.register(0x5e) & 1, "FPGA is still busy or awaiting a journal acknowledgment")
    number = last + 1
    with db:
        db.execute("INSERT INTO records VALUES (?,?,?,NULL)", (ident, number, message))
    s.exchange(21, message)
    wait_until(s, lambda: s.register(0x5d) == number, "FPGA did not commit this attendance record")
    return reconcile(s, db, ident, key, last, previous)


def drain_room(s, db, ident):
    """Save each room event before acknowledging the same queue entry."""
    count = int.from_bytes(s.exchange(3), "little")
    for _ in range(count):
        event = s.exchange(28)
        check(len(event) == 8, "Unexpected room event length")
        with db:
            db.execute("INSERT INTO room_events(session,board_ms,data) VALUES (?,?,?)",
                       (ident, int.from_bytes(event[:4], "little"), event))
        s.exchange(29, event)
    dropped = s.register(12)
    with db:
        db.execute("INSERT INTO overflow_samples(session,dropped) VALUES (?,?)", (ident, dropped))
    return count, dropped


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("database", type=Path)
    parser.add_argument("--port", default="auto")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--resume", metavar="SESSION")
    mode.add_argument("--verify", metavar="SESSION")
    mode.add_argument("--save-checkpoint", metavar="SESSION")
    parser.add_argument("--checkpoint", type=Path, help="Independent checkpoint file")
    args = parser.parse_args()
    if args.save_checkpoint and args.checkpoint is None:
        parser.error("--save-checkpoint requires --checkpoint PATH")
    if args.checkpoint and not (args.save_checkpoint or args.verify):
        parser.error("--checkpoint requires --verify or --save-checkpoint")
    with closing(connect(args.database)) as db:
        if args.save_checkpoint:
            ident = args.save_checkpoint
            count, head = verify(db, ident, secret_for(db, ident))
            save_checkpoint(args.checkpoint, ident, count, head)
            print(f"Saved an independent checkpoint for {count} records.")
            return
        if args.verify:
            count, _ = verify(db, args.verify, secret_for(db, args.verify))
            if args.checkpoint:
                check_checkpoint(db, args.checkpoint, args.verify, count)
            pending = db.execute("SELECT count(*) FROM records WHERE session=? AND tag IS NULL",
                                 (args.verify,)).fetchone()[0]
            print(f"PASS: {count} committed records match; {pending} unresolved submissions")
            return
        with open_uart(port_name(args.port)) as uart:
            s = Session(uart)
            s.exchange(18, b"\x01")
            try:
                ident, key = (args.resume, secret_for(db, args.resume)) if args.resume else start(s, db)
                last, previous = verify(db, ident, key)
                last, previous = reconcile(s, db, ident, key, last, previous)
                print(f"Session: {ident}")
                print("Enter 1–8 ASCII characters, :events to save room events, or :quit.")
                while True:
                    try:
                        line = input("Attendance> ").strip()
                    except EOFError:
                        break
                    if line == ":quit":
                        break
                    if line == ":events":
                        events, dropped = drain_room(s, db, ident)
                        print(f"Saved {events} room events. FPGA overwritten count: {dropped}")
                        continue
                    if not 1 <= len(line) <= 8 or not line.isascii() or not line.isprintable():
                        print("Enter 1 to 8 printable ASCII characters.")
                        continue
                    last, previous = append(s, db, ident, key, last, previous,
                                            line.encode("ascii").ljust(8, b" "))
                    print(f"PASS record {last} verified and saved to laptop before FPGA acknowledgment")
            finally:
                s.exchange(18, b"\x00")


if __name__ == "__main__":
    main()
