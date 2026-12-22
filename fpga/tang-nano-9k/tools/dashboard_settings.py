"""Save the dashboard accent on the laptop and apply it over USB."""
import argparse
import json
import os
import tempfile
from pathlib import Path

from dma_priority import check, open_uart, port_name
from terminal import Session


PALETTE = {"black": 0, "blue": 1, "green": 2, "cyan": 3,
           "red": 4, "magenta": 5, "yellow": 6, "white": 7}


def load(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    check(isinstance(data, dict) and data.get("version") == 1 and
          isinstance(data.get("accent"), str) and data["accent"] in PALETTE,
          "Invalid dashboard settings file")
    return data["accent"]


def save(path, color):
    check(color in PALETTE, "Unknown dashboard accent")
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=".dashboard-", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as file:
            json.dump({"version": 1, "accent": color}, file)
            file.write("\n")
            file.flush()
            os.fsync(file.fileno())
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


def apply(session, color):
    check(session.register(0x66) == 128 and session.register(0x5b) & 8,
          "Load the dashboard/memory image first")
    enabled = session.register(10) & 1
    if not enabled:
        session.exchange(18, b"\x01")
    try:
        session.exchange(30, bytes([PALETTE[color]]))
        check(session.register(0x67) == PALETTE[color], "Board returned the wrong accent")
    finally:
        if not enabled:
            session.exchange(18, b"\x00")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("settings", type=Path)
    parser.add_argument("--port", default="auto")
    parser.add_argument("--set", choices=sorted(PALETTE), metavar="COLOR")
    args = parser.parse_args()
    color = args.set if args.set is not None else load(args.settings)
    with open_uart(port_name(args.port)) as uart:
        apply(Session(uart), color)
    if args.set is not None:
        save(args.settings, color)
    print(f"PASS dashboard accent is {color}; laptop settings at {args.settings}")


if __name__ == "__main__":
    main()
