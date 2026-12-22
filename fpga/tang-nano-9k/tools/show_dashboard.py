"""Render the FPGA's small RGB tile map as an offline HTML page."""
import argparse
from pathlib import Path

from dma_priority import check, open_uart, port_name
from terminal import MODES, Session


COLORS = ("#121b28", "#477bff", "#44d483", "#52dfec",
          "#ff625f", "#ec7ee8", "#f2cb65", "#f6faff")


def read_rows(session):
    rows = [session.register(0x70 + row) for row in range(8)]
    check(all(word < (1 << 24) for word in rows), "Invalid FPGA tile row")
    return rows


def write_page(path, rows, mode):
    cells = []
    for row in rows:
        for col in range(8):
            value = (row >> (col * 3)) & 7
            cells.append(f'<span style="--color:{COLORS[value]}"></span>')
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>InduSync dashboard</title>
<style>
body{margin:0;background:#0b131e;color:#edf5fc;font:16px/1.5 system-ui}
main{max-width:780px;padding:32px;margin:auto}
h1{font-size:36px;margin:0;line-height:1.15}p{color:#abbece}
.mode{display:inline-block;border:1px solid #47637b;padding:4px 12px;
border-radius:20px;color:#dbecfc;font-weight:700;margin:16px 0}
.board{display:grid;grid-template-columns:repeat(8,1fr);gap:5px;
padding:16px;border:1px solid #2d435a;background:#0f1927;border-radius:14px}
.board span{aspect-ratio:2;background:var(--color);border-radius:4px}
.legend{display:grid;grid-template-columns:repeat(4,1fr);gap:10px;
text-align:center;color:#c5d7e9;margin:10px 0}
small{color:#abbece}
</style><main><h1>InduSync room dashboard</h1>
<span class="mode">""" + mode + """</span>
<div class="board" aria-label="Eight by eight FPGA status tile map">""" +
        "".join(cells) + """</div>
<div class="legend"><span>SPI</span><span>I²C</span><span>Array</span><span>Log</span></div>
<p>Top stripe: saved accent. Middle bars: room mode. Bottom lights: peripheral status.</p>
<small>Saved USB readback of the FPGA-generated 8×8 tile map.</small>
</main></html>""", encoding="utf-8"
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--port", default="auto")
    args = parser.parse_args()
    with open_uart(port_name(args.port)) as uart:
        s = Session(uart)
        check(s.register(0x66) == 128, "Load the dashboard/memory profile")
        rows = read_rows(s)
        mode = MODES[s.register(2) & 7]
    write_page(args.output, rows, mode)
    print(f"Saved FPGA dashboard: {args.output}")


if __name__ == "__main__":
    main()
