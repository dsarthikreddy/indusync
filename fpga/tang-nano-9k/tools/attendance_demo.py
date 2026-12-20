"""Read FPGA attendance records and validate the chain over the USB bench link."""
import argparse
import hmac
import json
import time
from pathlib import Path

import serial
from terminal import Session


# Reproducible lab key also in the FPGA RTL. Use only synthetic records.
BENCH_KEY = b"Jefe"
GENESIS = bytes(32)


def calculate_tag(sequence, event, previous):
    return hmac.digest(BENCH_KEY, b"A" + sequence.to_bytes(4, "big") + event + previous, "sha256")


def verify(records, checkpoint):
    previous = GENESIS
    for sequence, record in enumerate(records, 1):
        if record["sequence"] != sequence:
            raise ValueError(f"record {sequence}: missing or out of order")
        expected = calculate_tag(sequence, bytes.fromhex(record["event"]), previous)
        if not hmac.compare_digest(expected.hex(), record["hmac"]):
            raise ValueError(f"record {sequence}: HMAC mismatch")
        previous = expected
    if checkpoint != {"count": len(records), "head": previous.hex()}:
        raise ValueError("checkpoint mismatch: the end of the log changed")


def digits_at(session, base, first, count):
    return sum(session.register(base + first + i) << (32 * i) for i in range(count))


def read_record(session, sequence):
    base = 0x80 | ((sequence & 3) << 4)
    actual = session.register(base)
    if actual != sequence:
        raise RuntimeError(f"DMA slot expected record {sequence}, found {actual}")
    event = digits_at(session, base, 1, 2).to_bytes(8, "big")
    mac = digits_at(session, base, 3, 8).to_bytes(32, "big")
    return {"sequence": sequence, "event": event.hex(), "hmac": mac.hex()}


def exercise(port):
    with serial.Serial(port, 115200, timeout=0.06, write_timeout=0.25) as uart:
        session = Session(uart)
        if session.register(0x5E) >> 16 != 0x4154 or session.register(0x5D) != 0:
            raise RuntimeError("Load a fresh attendance bench image into SRAM first.")
        session.exchange(18, b"\x01")
        records = []
        for sequence in range(1, 7):
            event = b"ROOM" + sequence.to_bytes(4, "big")
            session.exchange(21, event)
            deadline = time.monotonic() + 0.5
            while session.register(0x5D) != sequence:
                if time.monotonic() >= deadline:
                    raise RuntimeError("The attendance DMA did not publish the record")
            record = read_record(session, sequence)
            if record["event"] != event.hex():
                raise RuntimeError("The copied event differs from the serial submission")
            records.append(record)
            print(f"Record {sequence}: FPGA HMAC stored by DMA")
        retained = [read_record(session, n) for n in range(3, 7)]
        if retained != records[-4:]:
            raise RuntimeError("The four-entry FPGA ring did not wrap correctly")
    checkpoint = {"count": len(records), "head": records[-1]["hmac"]}
    verify(records, checkpoint)
    print("PASS: all six FPGA HMAC values match Python and the four-entry ring wrapped correctly.")
    edited = [dict(record) for record in records]
    edited[1]["event"] = "ff" + edited[1]["event"][2:]
    for name, candidate in (("edited event", edited), ("missing entry", records[:2] + records[3:]),
                            ("deleted tail", records[:-1])):
        try:
            verify(candidate, checkpoint)
        except ValueError as error:
            print(f"ALERT: {name}: {error}")
        else:
            raise RuntimeError(f"Verifier missed the {name}")
    return records, checkpoint


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", help="For example COM9")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--verify", type=Path, help="Verify a saved JSON attendance log")
    parser.add_argument("--checkpoint", type=Path, help="Trusted count and head digest for --verify")
    args = parser.parse_args()
    if args.verify:
        if not args.checkpoint or args.port or args.output:
            parser.error("Use --verify LOG --checkpoint CHECKPOINT.")
        try:
            verify(json.loads(args.verify.read_text(encoding="utf-8")),
                   json.loads(args.checkpoint.read_text(encoding="utf-8")))
        except (OSError, KeyError, TypeError, ValueError) as error:
            raise SystemExit(f"ALERT: {error}")
        print("PASS: attendance records match the checkpoint.")
    else:
        if not args.port or args.checkpoint:
            parser.error("Specify a USB port for the board exercise.")
        port = args.port
        if port.lower() == "auto":
            from serial.tools import list_ports
            ports = [item.device for item in list_ports.comports()
                     if (item.vid, item.pid) == (0x0403, 0x6010)]
            if len(ports) != 1:
                parser.error("Expected one Tang Nano USB serial port. Specify its COM number.")
            port = ports[0]
        records, checkpoint = exercise(port)
        if args.output:
            args.output.write_text(json.dumps(records, indent=2) + "\n", encoding="utf-8")
            args.output.with_suffix(".checkpoint.json").write_text(
                json.dumps(checkpoint) + "\n", encoding="utf-8"
            )
