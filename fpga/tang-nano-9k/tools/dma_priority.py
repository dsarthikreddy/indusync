"""USB-only bench demo. Run via Show DMA and Scheduler.cmd on a fresh SRAM load."""
import argparse
import csv
import json
import random
import time
from datetime import datetime
from pathlib import Path

import serial
from serial.tools import list_ports
from attendance_demo import calculate_tag, read_record, verify, GENESIS
from terminal import Session, MODES

NAMES = {1: "EXIT", 2: "EMERGENCY", 4: "FAILSAFE", 8: "FAULT CHANGE",
         16: "ACCESS", 32: "SAMPLE", 64: "MODE CHANGE", 128: "RECOVER"}


def check(ok, message):
    if not ok:
        raise RuntimeError(message)


def port_name(port):
    if port.lower() != "auto":
        return port
    ports = [p.device for p in list_ports.comports() if (p.vid, p.pid) == (0x403, 0x6010)]
    check(len(ports) == 1, "Connect exactly one Tang USB debugger and close serial viewers.")
    return ports[0]


def open_uart(port):
    return serial.Serial(port, 115200, timeout=0.06, write_timeout=0.3)


def board_id(s):
    check(s.register(0) == 0x53524F4D and s.register(0x5B) >> 16 == 0x5256,
          "Expected the InduSync classroom CPU.")


def scheduler(s, writer):
    print("\n1 / EVENT SCHEDULER   |   Read the actual FPGA event queue")
    count = 0
    seen = set()

    def read(label, faults=None):
        size = int.from_bytes(s.exchange(3), "little")
        check(size <= 32, "Bad queue length")
        kinds = []
        for index in range(size):
            raw = s.exchange(6)
            check(len(raw) == 8 and raw[4] in NAMES, f"Invalid event {raw.hex()}")
            kind = raw[4]
            kinds.append(kind)
            if faults is not None:
                faults.append(int.from_bytes(raw[5:7], "little"))
            writer.writerow([label, index+1, int.from_bytes(raw[:4], "little"), f"0x{kind:02X}",
                             NAMES[kind], MODES[raw[7] & 7], raw.hex()])
        return kinds

    def order(*groups):
        # Each group is a set of simultaneous requests followed by enough idle
        # clocks to drain it. Account for rotating service every eighth grant.
        nonlocal count
        result = []
        for group in groups:
            todo = sorted(group)
            while todo:
                start = (count // 8) % 8 if count % 8 == 7 else 0
                winner = next((v for v in todo if v >= (1 << start)), todo[0])
                todo.remove(winner)
                result.append(winner)
                count += 1
        return result

    def compare(name, expected, quiet=False, expected_faults=None):
        faults = []
        got = read(name, faults)
        check(got == expected, f"{name}: expected {expected}, got {got}")
        if expected_faults is not None:
            check(faults == expected_faults, f"{name}: unexpected live faults {faults}")
        seen.update(got)
        if not quiet:
            print("PASS", name, " | ", " > ".join(NAMES[k] for k in got))

    def sample(bits):
        s.exchange(17, bytes([bits, 25, 0]))

    def qualify():
        for bit in (0, 1, 0, 1):
            s.exchange(16, bytes([bit]))
            time.sleep(0.095)

    check(s.register(2) == 5, "Expected watchdog failsafe at startup")
    startup = read("Startup")
    count = len(startup)
    check(4 in startup and count < 32, "Expected fresh boot with watchdog event")
    sample(0x06)  # exit + denied access + sample, asserted in the same clock
    compare("Exit + denied entry together", order([1, 16, 32]))
    sample(0x10)
    # Hazard is latched one cycle after SAMPLE. Three new sources compete.
    compare("Hazard input", order([32], [2, 8, 64]))
    status = s.exchange(1)
    check(status[2] & 7 == 4 and status[0] & 0x59 == 0x59, "Emergency lost to failsafe")
    print("PASS EMERGENCY overrides FAILSAFE for logical exit")

    burst = []
    for i in range(24):
        wants_exit = i % 3 != 0
        sample(0x14 if wants_exit else 0x10)
        burst.extend(order([1, 32] if wants_exit else [32]))
    compare("Queue overflow", burst[-32:], quiet=True)
    check(int.from_bytes(s.exchange(3), "little") == 0, "Queue did not drain")
    print("PASS 40 events into 32 places | newest 32 in order, queue emptied")
    sample(0)
    compare("Clear hazard", order([32], [8]), quiet=True)
    qualify()
    check(s.register(2) == 4, "Emergency cleared without recovery")
    s.exchange(19)
    compare("Heartbeat + recovery", order([8], [128], [64]))
    check(s.register(2) == 2, "Recovery did not return NORMAL")
    time.sleep(0.56)
    check(s.register(2) == 5, "Expected heartbeat timeout")
    compare("Heartbeat stopped", order([4, 8, 64]))
    qualify()
    check(s.register(2) == 6, "Expected RECOVERY after heartbeat restart")
    s.exchange(19)
    # The first late beat raises and then clears the one-cycle cadence
    # flag. Heartbeat loss remains set until the third correctly spaced beat.
    compare("Heartbeat restarted", order([8], [8], [8, 64], [128], [64]),
            expected_faults=[3, 2, 0, 0, 0, 0])
    check(s.register(2) == 2 and seen == set(NAMES), "Missing NORMAL or event type")
    print("PASS 8/8 event types | NORMAL > FAILSAFE > RECOVERY > NORMAL")


def dma(s, out, writer):
    print("\n2 / ATTENDANCE DMA   |   Read the actual four FPGA memory slots")
    check(s.register(0x5D) == 0 and s.register(0x5E) == 0x41540001, "Expected empty attendance RAM")
    for slot in range(4):
        check(s.register(0x80 + 16*slot) == 0, "Stale slot before first write")
    rng = random.Random(905)
    records = []
    previous = GENESIS
    for n in range(1, 65):
        event = (b"ROOM" + n.to_bytes(4, "big") if n <= 6 else
                 bytes(8) if n == 7 else b"\xff"*8 if n == 8 else rng.randbytes(8))
        s.exchange(21, event)
        deadline = time.monotonic() + 0.6
        while s.register(0x5D) != n:
            check(time.monotonic() < deadline, f"DMA commit timeout at {n}")
        record = read_record(s, n)
        previous = calculate_tag(n, event, previous)
        check(record["event"] == event.hex() and record["hmac"] == previous.hex(),
              f"Wrong record or HMAC at {n}")
        records.append(record)
        writer.writerow([n, n % 4, n-4 if n > 4 else "", event.hex(), previous.hex(), "PASS"])
        if n <= 6:
            replace = f"   replaces #{n-4}" if n > 4 else ""
            print(f"  ROOM #{n}  ->  slot {n%4}   data + HMAC OK{replace}")
        if n == 6 or n % 16 == 0:
            retained = [read_record(s, j) for j in range(n-3, n+1)]
            check(retained == records[-4:], f"Wrong ring at {n}")
            print(f"  After {n:2}: oldest to newest  " + "  ".join(str(r["sequence"]) for r in retained))
    check(s.register(0x5E) == 0x41540001, "DMA did not return ready")
    checkpoint = {"count": len(records), "head": previous.hex()}
    verify(records, checkpoint)
    (out / "attendance.json").write_text(json.dumps(records, indent=2), encoding="utf8")
    (out / "checkpoint.json").write_text(json.dumps(checkpoint), encoding="utf8")
    print("PASS 64/64 records | 11 words each | data and HMAC matched Python")
    edited = [dict(r) for r in records]
    edited[0]["event"] = "ff"*8
    for bad in (edited, records[:8]+records[9:], records[:-1]):
        try:
            verify(bad, checkpoint)
        except ValueError:
            continue
        raise RuntimeError("Damaged host copy accepted")
    print("PASS Laptop caught edit, middle deletion and tail deletion using checkpoint")
    s.exchange(18, b"\x00")
    try:
        s.exchange(21, bytes(8))
    except ValueError as exc:
        if str(exc) != "FPGA returned NAK reason 04":
            raise
    else:
        raise RuntimeError("Test-off did not block append")
    check(s.register(0x5D) == 64, "Record written with test mode off")
    print("PASS Writing disabled after test-off")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("port")
    p.add_argument("action", choices=["preflight", "run", "restored"])
    p.add_argument("folder", type=Path)
    args = p.parse_args()
    port = port_name(args.port)
    print(datetime.now().isoformat(timespec="seconds"), port, args.action)
    if args.action == "run":
        time.sleep(1.15)
    with open_uart(port) as uart:
        s = Session(uart)
        if args.action == "preflight":
            print("USB serial port available. Keep USB connected.")
            return
        board_id(s)
        if args.action == "restored":
            check(s.register(0x56) == 0x20 and s.register(10) == 0 and not s.register(0x5B) & 2,
                  "Expected original classroom CPU with bench mode off")
            print("PASS Original classroom image responding, bench mode OFF")
            return
        check(s.register(0x60) >> 16 == 0x4350, "Expected CPU-array release")
        s.exchange(18, b"\x01")
        try:
            with (args.folder/"events.csv").open("w", newline="", encoding="utf8") as f:
                w = csv.writer(f)
                w.writerow(["Example","Order","FPGA ms","Kind","Event","Mode","Raw packet data"])
                scheduler(s, w)
            with (args.folder/"dma.csv").open("w", newline="", encoding="utf8") as f:
                w = csv.writer(f)
                w.writerow(["Record","Slot","Replaces","Event hex","HMAC SHA256","Check"])
                dma(s, args.folder, w)
        finally:
            s.exchange(18, b"\x00")
        print("DMA AND SCHEDULER BOARD TESTS PASSED")


if __name__ == "__main__":
    main()
