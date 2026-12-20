"""Windows USB UART terminal for the standalone bench images."""

import argparse
import binascii
import hmac
from pathlib import Path
import sys
import time


def signed_nibble(value):
    return ((value + 8) & 15) - 8

MODES = ("RESET", "INITIALIZATION", "NORMAL", "WARNING", "EMERGENCY", "FAILSAFE", "RECOVERY")
OUTPUTS = ("DOOR", "FAN", "LIGHTS", "EGRESS", "EMERGENCY", "WARNING", "FAILSAFE", "HEARTBEAT")


def packet(command, sequence, payload=b""):
    if len(payload) > 8:
        raise ValueError("Payload must be at most 8 bytes")
    body = bytes((1, command, len(payload), sequence)) + payload
    return b"\xa5" + body + binascii.crc_hqx(body, 0xFFFF).to_bytes(2, "little")


def receive(port, sequence):
    deadline = time.monotonic() + 0.35
    while time.monotonic() < deadline:
        if port.read(1) != b"\xa5":
            continue
        header = port.read(4)
        if len(header) != 4 or header[0] != 1 or header[2] > 8:
            continue
        tail = port.read(header[2] + 2)
        if len(tail) != header[2] + 2:
            continue
        crc = int.from_bytes(tail[-2:], "little")
        if crc == binascii.crc_hqx(header + tail[:-2], 0xFFFF) and header[3] == sequence:
            return header[1], tail[:-2]
    raise TimeoutError("No matching response. Check the COM port and loaded build.")


class Session:
    def __init__(self, port):
        self.port = port
        self.sequence = 0

    def exchange(self, command, payload=b""):
        self.sequence = (self.sequence + 1) & 255
        self.port.write(packet(command, self.sequence, payload))
        response, data = receive(self.port, self.sequence)
        if response == 255:
            raise ValueError(f"FPGA returned NAK reason {data.hex()}")
        if response != command | 128:
            raise ValueError(f"Unexpected response {response:02X}")
        return data

    def status(self):
        data = self.exchange(1)
        mode = data[2] & 7
        print(MODES[mode], " ".join(
            f"{name}={'ON' if data[0] & (1 << bit) else 'OFF'}"
            for bit, name in enumerate(OUTPUTS)
        ))
        return mode, data[0]

    def register(self, address):
        return int.from_bytes(self.exchange(7, bytes((address,))), "little")

    def cpu_demo(self):
        initial = self.register(0x5B)
        if initial >> 16 != 0x5256 or initial & 2:
            raise RuntimeError("The programmable CPU did not boot")
        self.exchange(18, b"\x01")
        for sample in (b"\x00\x19\x00", b"\x08\x29\x00", b"\x03\x1c\x00"):
            self.exchange(17, sample)
            expected = (int.from_bytes(sample, "little") ^ 0x5A5A1234) + 7
            deadline = time.monotonic() + 0.25
            while self.register(0x5C) != expected:
                if time.monotonic() >= deadline:
                    raise RuntimeError(f"C firmware failed to write checksum 0x{expected:08X}")
            print(f"C firmware checked sample {sample.hex()}: 0x{expected:08X}")
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            current = self.register(0x5B)
            if current & 2 or current >> 16 != 0x5256:
                raise RuntimeError("The programmable CPU halted during the test")
            transitions = ((current >> 8) - (initial >> 8)) & 255
            if transitions >= 2:
                print("C firmware toggled the physical LED output at least twice.")
                return
            time.sleep(0.03)
        raise RuntimeError("C firmware did not toggle the LED twice")

    def compact_demo(self, check_labels=False):
        before = [self.register(0x51 + index) for index in range(4)]
        payload = bytes((8, 25, 0))
        self.exchange(18, b"\x01")
        self.exchange(17, payload)
        if not self.register(0x50) & 2 or not self.register(0x55) & 1:
            raise RuntimeError("An accelerator did not finish")
        word = int.from_bytes(payload, "little")
        for index in range(2):
            expected = ((before[index] + index + 1) & 0xFFFFFFFF) ^ word
            if self.register(0x51 + index) != expected or self.register(0x53 + index) != (before[2 + index] + 5) & 255:
                raise RuntimeError(f"Core {index + 1} did not execute its event routine")
            print(f"Core {index + 1} executed 5 instructions. Checksum 0x{expected:08X}")
        winners = []
        for row in range(4):
            scores = []
            for col in range(4):
                expected = sum(
                    signed_nibble((8 if k % 2 else 25) + row + k)
                    * signed_nibble((25 if k % 2 else 8) - k - col)
                    for k in range(8)
                )
                received = self.register(0x40 + 4 * row + col)
                if received != expected & 0xFFFFFFFF:
                    raise RuntimeError(f"Incorrect systolic cell [{row}, {col}]")
                scores.append(expected)
            print(f"Grid row {row}: {scores}")
            winners.append(max(range(4), key=scores.__getitem__))
        if check_labels:
            expected = 0x434C0100 | sum(winner << (2 * row) for row, winner in enumerate(winners))
            actual = self.register(0x5A)
            if actual != expected:
                raise RuntimeError(f"Score labels: expected 0x{expected:08X}, got 0x{actual:08X}")
            names = ("normal", "fire", "intruder", "overcrowded")
            print("Bench score labels by row: " + ", ".join(names[winner] for winner in winners))
        digest = b"".join(self.register(0x58 + index).to_bytes(4, "big") for index in range(2))
        if not hmac.compare_digest(digest, hmac.digest(b"Jefe", payload[::-1], "sha256")[:8]):
            raise RuntimeError("HMAC tag does not match the independent Python result")
        print(f"HMAC-SHA-256 tag matched: {digest.hex()}")
        self.exchange(20, digest[:8])
        if self.register(0x57) != 3:
            raise RuntimeError("Hardware rejected a correct HMAC tag")
        self.exchange(20, digest[:8])
        if self.register(0x57) != 2:
            raise RuntimeError("The hardware did not reject a reused ticket")
        print("Hardware tag check accepted the fresh tag and rejected reuse.")
        bus_result = self.register(0x56)
        if bus_result & 32:
            expected_buses = 0x63 if bus_result & 64 else 0x3F
            deadline = time.monotonic() + 0.5
            while bus_result != expected_buses and time.monotonic() < deadline:
                bus_result = self.register(0x56)
            if bus_result != expected_buses:
                raise RuntimeError(f"Digital loopback result mask: 0x{bus_result:02X}")
            if expected_buses == 0x63:
                print("SPI and I2C digital loopbacks matched.")
            else:
                print("SPI, I2C, CAN, Ethernet MAC and replay-link digital loopbacks matched.")
        if check_labels:
            # This second bench vector produces each label once, in reverse order.
            self.exchange(17, b"\x03\x1c\x00")
            if self.register(0x5A) != 0x434C011B:
                raise RuntimeError("The four-label bench vector did not match")
            print("Four-label bench vector: overcrowded, intruder, fire, normal")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="Windows serial port, for example COM9")
    parser.add_argument("action", choices=("echo", "id", "status", "heartbeat", "faults", "events",
                                           "test-on", "test-off", "sample", "recover", "demo", "compact-demo", "class-demo", "cpu-demo"))
    parser.add_argument("--seconds", type=float, default=5)
    parser.add_argument("--sample", type=lambda value: bytes.fromhex(value), default=b"\x00\x19\x00")
    parser.add_argument("--recover", action="store_true", help="Enable bench mode and request recovery after qualification.")
    parser.add_argument("--check", action="store_true", help="Assert expected room states during the demo.")
    args = parser.parse_args()
    local_packages = Path(__file__).resolve().parents[1] / "build/python-packages"
    if local_packages.is_dir():
        sys.path.insert(0, str(local_packages))
    try:
        import serial
    except ImportError:
        parser.exit(1, "Python package pyserial is required for the terminal.\n")
    if args.port.lower() == "auto":
        from serial.tools import list_ports
        ports = [port.device for port in list_ports.comports()
                 if (port.vid, port.pid) == (0x0403, 0x6010)]
        if len(ports) != 1:
            parser.error("Expected one Tang Nano USB serial port. Check Device Manager and specify its COM number.")
        args.port = ports[0]
    with serial.Serial(args.port, 115200, timeout=0.06, write_timeout=0.25) as port:
        port.reset_input_buffer()
        session = Session(port)
        if args.action == "echo":
            port.write(b"SmartRoom")
            if port.read(9) != b"SmartRoom":
                raise RuntimeError("Build A echo failed")
            print("Build A echo passed")
        elif args.action == "id":
            value = int.from_bytes(session.exchange(7, b"\0"), "little")
            print(f"ID 0x{value:08X}")
            if value != 0x53524F4D:
                raise RuntimeError("Unexpected ID")
        elif args.action == "status":
            session.status()
        elif args.action == "faults":
            data = session.exchange(2)
            print(f"Live 0x{int.from_bytes(data[:2], 'little'):04X}  Sticky 0x{int.from_bytes(data[2:], 'little'):04X}")
        elif args.action == "events":
            count = int.from_bytes(session.exchange(3), "little")
            print(f"{count} event(s)")
            for _ in range(count):
                data = session.exchange(6)
                print(f"{int.from_bytes(data[:4], 'little')} ms  event=0x{data[4]:02X}  faults=0x{int.from_bytes(data[5:7], 'little'):04X}  mode={data[7] & 7}")
        elif args.action in ("test-on", "test-off"):
            session.exchange(18, bytes((args.action == "test-on",)))
        elif args.action == "sample":
            if len(args.sample) != 3:
                parser.error("A sample requires exactly three hex bytes")
            session.exchange(17, args.sample)
            session.status()
        elif args.action == "recover":
            session.exchange(19)
            session.status()
        elif args.action in ("compact-demo", "class-demo"):
            session.compact_demo(check_labels=args.action == "class-demo")
        elif args.action == "cpu-demo":
            session.cpu_demo()
        else:
            if args.recover or args.action == "demo":
                session.exchange(18, b"\x01")
            if args.action == "demo":
                # Refresh the simulated room so a previous demo's stale sample
                # cannot block the next demo's explicit recovery.
                session.exchange(17, b"\x00\x19\x00")
            start = time.monotonic()
            cycles = 50 if args.action == "demo" else max(1, round(args.seconds * 10))
            for cycle in range(cycles):
                delay = start + cycle * 0.1 - time.monotonic()
                if delay > 0:
                    time.sleep(delay)
                session.exchange(16, bytes((cycle & 1,)))
                if (args.recover or args.action == "demo") and cycle == 4:
                    session.exchange(19)
                if args.action == "demo":
                    if cycle == 6:
                        print("Requesting entry with occupancy and 41 C")
                        session.exchange(17, b"\x09\x29\x00")
                        mode, outputs = session.status()
                        if args.check and (mode != 3 or outputs & 0xF7 != 0xA7):
                            raise RuntimeError("Expected warning with logical door, fan, lights and heartbeat active")
                    elif cycle > 6 and cycle % 5 == 0:
                        session.exchange(17, b"\x08\x29\x00")
                    if cycle == 40:
                        print("Checking automatic door closing")
                        mode, outputs = session.status()
                        if args.check and (mode != 3 or outputs & 0xF7 != 0xA6):
                            raise RuntimeError("Expected the logical door to close while warning remains active")
                if cycle % 5 == 4:
                    session.status()
            time.sleep(0.55)
            mode, outputs = session.status()
            if args.action == "demo" and args.check:
                if mode != 5 or outputs & 0xF7 != 0x64:
                    raise RuntimeError("Expected heartbeat timeout to enter failsafe")
                print("Room checks passed: warning, timed door close and heartbeat failsafe.")
                session.exchange(17, b"\x04\x19\x00")
                _, outputs = session.status()
                if outputs & 0x0D != 0x0D:
                    raise RuntimeError("A bench exit request did not open the logical egress")
                session.exchange(17, b"\x10\x19\x00")
                mode, outputs = session.status()
                if mode != 4 or outputs & 0x1F != 0x1D:
                    raise RuntimeError("Bench emergency did not give egress priority")
                session.exchange(17, b"\x00\x19\x00")
                for heartbeat in range(6):
                    session.exchange(16, bytes((heartbeat & 1,)))
                    time.sleep(0.1)
                session.exchange(19)
                mode, outputs = session.status()
                if mode != 2 or outputs & 0xD0 != 0x80:
                    raise RuntimeError("Bench emergency did not recover to normal")
                print("Room checks passed: simulated exit, emergency priority and recovery.")


if __name__ == "__main__":
    main()
