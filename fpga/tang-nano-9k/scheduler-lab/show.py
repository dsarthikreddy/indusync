"""Send simultaneous event masks to the standalone board experiment."""
import argparse
import sys
from pathlib import Path

import serial
from serial.tools import list_ports

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from terminal import Session

CASES = {"1": 0x31, "2": 0x4A, "3": 0xFF, "4": 0x20}
NAMES = dict(zip((1 << i for i in range(8)), (
    "EXIT", "EMERGENCY", "FAILSAFE", "FAULT CHANGE",
    "ACCESS", "SAMPLE", "MODE CHANGE", "RECOVER",
)))


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def port_name(port):
    if port.lower() != "auto":
        return port
    ports = [item.device for item in list_ports.comports()
             if (item.vid, item.pid) == (0x0403, 0x6010)]
    check(len(ports) == 1, "Connect one Tang Nano or specify its COM port.")
    return ports[0]


def expected_order(mask, age):
    winners = []
    while mask:
        start = (age // 8) % 8 if age % 8 == 7 else 0
        for step in range(8):
            winner = 1 << ((start + step) % 8)
            if mask & winner:
                winners.append(winner)
                mask &= ~winner
                age += 1
                break
    return winners


def test(uart, mask, age):
    uart.write(bytes([mask]))
    winners = []
    for _ in range(9):
        raw = uart.read(1)
        check(bool(raw), "No complete reply from the FPGA. Check the loaded image and USB.")
        if raw == b"\x00":
            break
        winners.append(raw[0])
    else:
        raise RuntimeError("The FPGA reply did not finish after eight possible winners.")
    expected = expected_order(mask, age)
    check(winners == expected,
          f"Mask 0x{mask:02X}: expected {expected}, FPGA returned {winners}")
    return winners


def show_turn_demo(uart, age):
    """Send the same pair on a normal turn and then on a rotating turn."""
    setup_count = (13 - age) % 64
    for _ in range(setup_count):
        age += len(test(uart, 0x20, age))

    reports = [
        "SAME TWO REQUESTS, TWO DIFFERENT ORDERS",
        f"Setup: {setup_count} single-event turns to reach a known test position.",
        "Input for both rounds: [EXIT] [RECOVER] arrive together.",
    ]
    for title in ("A. Normal pick", "B. Rotating pick"):
        winners = test(uart, 0x81, age)
        reports.extend([
            "",
            title,
            "  Waiting: [EXIT] [RECOVER]",
            f"  Pick #{age + 1}: [{NAMES[winners[0]]}]  |  Still waiting: [{NAMES[winners[1]]}]",
            f"  Pick #{age + 2}: [{NAMES[winners[1]]}]  |  Still waiting: none",
        ])
        age += len(winners)

    reports.extend([
        "",
        "PASS: Same input. On the rotating turn, RECOVER got to go first.",
        "Both orders above came back over USB from the FPGA.",
    ])
    output = Path(__file__).resolve().parent / "build" / "turn-demo.txt"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text("\n".join(reports) + "\n", encoding="utf-8")
    print("\n".join(reports))
    print(f"Saved result: {output}")
    return age


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["preflight", "run", "restored"])
    parser.add_argument("--port", default="auto")
    parser.add_argument("--sweep", action="store_true")
    args = parser.parse_args()
    port = port_name(args.port)
    with serial.Serial(port, 115200, timeout=0.15, write_timeout=0.3) as uart:
        if args.action in ("preflight", "restored"):
            session = Session(uart)
            check(session.register(0) == 0x53524F4D, "Expected the original classroom USB image.")
            if args.action == "restored":
                check(session.register(0x56) == 0x20, "Wrong classroom profile")
                print("PASS: Original classroom demo restored.")
            else:
                print(f"USB ready on {port}.")
            return

        age = 0
        if args.sweep:
            for _ in range(2):
                for mask in range(256):
                    age += len(test(uart, mask, age))
            print(f"PASS: 512 requests, {age} grants matched the reference.")
            return

        print("1 = EXIT + ACCESS + SAMPLE")
        print("2 = EMERGENCY + FAULT CHANGE + MODE CHANGE")
        print("3 = all eight events   |   4 = SAMPLE only")
        print("5 = show the same two events swapping order   |   q = quit")
        while True:
            try:
                choice = input("\nScheduler> ").strip().lower()
            except EOFError:
                break
            if choice == "q":
                break
            if choice == "5":
                age = show_turn_demo(uart, age)
                continue
            if choice not in CASES:
                print("Type 1, 2, 3, 4, 5 or q and press Enter.")
                continue
            mask = CASES[choice]
            winners = test(uart, mask, age)
            age += len(winners)
            print("FPGA chose " + " > ".join(NAMES[kind] for kind in winners))
            print("PASS: Hardware order matched the scheduler rules.")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, serial.SerialException) as error:
        raise SystemExit(str(error)) from None
