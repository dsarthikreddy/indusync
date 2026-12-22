"""Manual tests of the real FPGA event scheduler over its USB UART."""
import argparse

from serial import SerialException

from dma_priority import NAMES, board_id, check, open_uart, port_name
from terminal import MODES, Session


def read_events(session):
    count = int.from_bytes(session.exchange(3), "little")
    check(count <= 32, "Bad event count")
    events = []
    for _ in range(count):
        data = session.exchange(6)
        check(len(data) == 8 and data[4] in NAMES, "Unexpected event reply")
        events.append((int.from_bytes(data[:4], "little"), data[4], data[7] & 7))
    return events


def show(events):
    if not events:
        print("No new events.")
    for position, (tick, kind, mode) in enumerate(events, 1):
        print(f"  {position:2}. {tick:6} ms  {NAMES[kind]:12}  0x{kind:02X}  {MODES[mode]}")


def test_keyboard(session):
    read_events(session)
    # Bit 2 asks for exit and bit 1 marks denied access. The same packet
    # also creates the sample event. These requests share an FPGA clock tick.
    session.exchange(17, bytes((0x06, 25, 0)))
    events = read_events(session)
    show(events)
    selected = [kind for _, kind, _ in events if kind in (1, 16, 32)]
    check(sorted(selected) == [1, 16, 32], "Expected one exit, access and sample")
    print("Actual order: " + " > ".join(NAMES[kind] for kind in selected))
    if selected == [1, 16, 32]:
        print("PASS: EXIT was first, followed by ACCESS and SAMPLE.")
    else:
        print("All three were logged. The usual order can change on a rotating grant.")


def test_s1(session):
    read_events(session)
    print("Now hold the physical S1 button for 3 seconds, then let go.")
    input("After you let go, press Enter here to read the FPGA log. ")
    events = read_events(session)
    show(events)
    emergency = [NAMES[kind] for _, kind, mode in events if mode == 4]
    if "EMERGENCY" in emergency:
        print("Emergency-mode entries: " + " > ".join(emergency))
    else:
        print("No new emergency event. For a fresh attempt, quit and relaunch so the latch starts clear.")


def run(session):
    session.exchange(18, b"\x01")
    try:
        while True:
            print("\n1 = simultaneous keyboard requests")
            print("2 = real S1 button test")
            print("q = finish and restore the classroom demo")
            try:
                choice = input("Scheduler> ").strip().lower()
            except EOFError:
                return
            if choice == "1":
                test_keyboard(session)
            elif choice == "2":
                test_s1(session)
            elif choice == "q":
                return
            else:
                print("Type 1, 2, or q, then press Enter.")
    finally:
        session.exchange(18, b"\x00")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", default="auto")
    parser.add_argument("--check-port", action="store_true")
    parser.add_argument("--check-restored", action="store_true")
    args = parser.parse_args()
    port = port_name(args.port)
    with open_uart(port) as uart:
        session = Session(uart)
        board_id(session)
        if args.check_restored:
            check(session.register(0x56) == 0x20 and session.register(10) == 0,
                  "Expected the normal classroom image with bench mode off.")
            print("PASS: Normal classroom demo restored.")
        elif args.check_port:
            print(f"USB ready on {port}.")
        else:
            run(session)


if __name__ == "__main__":
    try:
        main()
    except SerialException as error:
        raise SystemExit(f"USB serial port unavailable: {error}") from None
