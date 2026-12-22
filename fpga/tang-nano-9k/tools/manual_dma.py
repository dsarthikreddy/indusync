"""Type an event and read back the FPGA's attendance memory over USB."""
import argparse
import time

import serial
from serial.tools import list_ports

from attendance_demo import GENESIS, calculate_tag, read_record
from terminal import Session


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def port_name(port):
    if port.lower() != "auto":
        return port
    ports = [item.device for item in list_ports.comports()
             if (item.vid, item.pid) == (0x0403, 0x6010)]
    check(len(ports) == 1, "Connect one Tang Nano and close other serial viewers.")
    return ports[0]


def show_slots(session, committed):
    print("FPGA memory now")
    for slot in range(4):
        number = session.register(0x80 + 16 * slot)
        if not number:
            print(f"  Slot {slot}: empty")
            continue
        check(number % 4 == slot and max(1, committed - 3) <= number <= committed,
              f"Unexpected record {number} in slot {slot}")
        record = read_record(session, number)
        event = bytes.fromhex(record["event"]).decode("ascii").rstrip()
        print(f"  Slot {slot}: record {number}, {event}")


def run(session):
    check(session.register(0x5E) == 0x41540001 and session.register(0x5D) == 0,
          "Load a fresh attendance image into SRAM using Test Only DMA.cmd.")
    session.exchange(18, b"\x01")
    count, previous = 0, GENESIS
    try:
        print("\nType one practice message (1 to 8 printable ASCII characters).")
        print("Try ALI, MAYA, RAVI, TARA, ZARA. Type :slots to look or :quit to finish.")
        show_slots(session, count)
        while True:
            try:
                message = input("\nDMA> ").strip()
            except EOFError:
                break
            if message.lower() == ":quit":
                break
            if message.lower() == ":slots":
                show_slots(session, count)
                continue
            if not 1 <= len(message) <= 8 or any(not 32 <= ord(c) <= 126 for c in message):
                print("Enter 1 to 8 letters, digits or other printable ASCII characters.")
                continue
            payload = message.encode("ascii").ljust(8, b" ")
            expected = count + 1
            session.exchange(21, payload)
            start = time.monotonic()
            while True:
                observed = session.register(0x5D)
                if observed == expected:
                    break
                check(observed == count and time.monotonic() - start < 0.6,
                      f"Expected record {expected}, got {observed}. Stop before retrying.")
            record = read_record(session, expected)
            tag = calculate_tag(expected, payload, previous)
            check(record["event"] == payload.hex() and record["hmac"] == tag.hex(),
                  f"FPGA readback mismatch on record {expected}")
            count, previous = expected, tag
            print(f"PASS: FPGA saved record {count}, {message}, in slot {count % 4}.")
            if count > 4:
                print(f"  This replaced record {count - 4}.")
            show_slots(session, count)
    finally:
        session.exchange(18, b"\x00")
    print(f"DMA session finished. Confirmed {count} record(s) on the FPGA.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", default="auto")
    parser.add_argument("--check-port", action="store_true")
    parser.add_argument("--check-restored", action="store_true")
    args = parser.parse_args()
    port = port_name(args.port)
    with serial.Serial(port, 115200, timeout=0.06, write_timeout=0.3) as uart:
        session = Session(uart)
        check(session.register(0) == 0x53524F4D, "Expected the Tang Nano classroom protocol.")
        if args.check_restored:
            check(session.register(0x56) == 0x20 and session.register(10) == 0,
                  "Expected the original classroom image with bench mode off.")
            print("PASS: Normal classroom demo restored.")
        elif args.check_port:
            print(f"USB ready on {port}.")
        else:
            run(session)


if __name__ == "__main__":
    main()
