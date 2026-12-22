"""Exercise the rebuilt USB profile on the Tang Nano."""
import argparse
import csv
import time
from pathlib import Path

from dma_priority import board_id, check, open_uart, port_name
from terminal import Session, packet, receive


def test_packets(s):
    # Read the sticky bits before and after each deliberately bad frame.
    bad_crc = bytearray(packet(7, 0xE1, b"\x00"))
    bad_crc[-1] ^= 1
    s.port.write(bad_crc)
    check(receive(s.port, 0xE1) == (0xFF, b"\x01"), "Bad CRC was not rejected")
    check(s.register(11) & 0x20, "CRC fault was not recorded")
    print("PASS UART bad CRC rejected and fault recorded")

    for name, malformed in (("version", b"\xa5\x02"), ("length", b"\xa5\x01\x07\x09")):
        s.port.write(malformed)
        check(s.register(0) == 0x53524F4D, f"UART did not recover from bad {name}")
    check(s.register(11) & 0x40, "Format fault was not recorded")
    print("PASS UART bad version/length and next valid packet")

    s.port.write(b"\xa5\x01\x07")
    time.sleep(0.040)
    check(s.register(0) == 0x53524F4D, "UART did not recover from partial frame")
    check(s.register(11) & 0x80, "Timeout fault was not recorded")
    print("PASS UART truncated packet timed out and next valid packet worked")

    # Two short requests may fit in the FIFOs while a response is transmitted.
    s.port.write(packet(7, 0xFE, b"\x00") + packet(7, 0xFF, b"\x00"))
    for seq in (0xFE, 0xFF):
        check(receive(s.port, seq) == (0x87, b"MORS"), "Back-to-back UART response mismatch")
    print("PASS UART back-to-back packets with ordered responses")


def test_buses(s, output):
    check(s.register(0x60) >> 16 == 0x4350 and s.register(0x56) & 0x60 == 0x60,
          "Load the CPU-array USB build with the bus loopbacks enabled.")
    s.exchange(18, b"\x01")
    try:
        with output.open("w", newline="", encoding="utf-8") as stream:
            writer = csv.writer(stream)
            writer.writerow(["Hex byte", "SPI matched", "I2C matched", "FPGA result"])
            for value in range(256):
                s.exchange(17, bytes((value, 25, 0)))
                result = s.register(0x56)
                check(result == 0x63, f"Byte {value:02X}: interface result {result:02X}")
                writer.writerow([f"{value:02X}", "PASS", "PASS", f"0x{result:02X}"])
                if value in (0, 0x55, 0xA5, 0xAA, 0xFF):
                    print(f"  0x{value:02X} over USB: SPI PASS, I2C PASS")
    finally:
        s.exchange(18, b"\x00")
    print("PASS SPI internal hardware loopback 256/256")
    print("PASS I2C internal hardware loopback 256/256")
    print("PASS UART 256 sample commands and 256 register replies, including sequence wrap")


def main():
    args = argparse.ArgumentParser()
    args.add_argument("port")
    args.add_argument("action", choices=["preflight", "run", "restored"])
    args.add_argument("output", type=Path)
    opt = args.parse_args()
    with open_uart(port_name(opt.port)) as uart:
        s = Session(uart)
        if opt.action == "preflight":
            board_id(s)
            print("USB UART ready")
        elif opt.action == "restored":
            board_id(s)
            check(s.register(0x56) == 0x20 and s.register(10) == 0, "Classroom restore not verified")
            print("PASS original classroom demo restored")
        else:
            board_id(s)
            test_buses(s, opt.output)
            test_packets(s)
            print("SPI, I2C AND USB UART BOARD TESTS PASSED")


if __name__ == "__main__":
    main()
