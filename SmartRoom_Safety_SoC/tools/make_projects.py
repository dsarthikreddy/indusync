from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sources = (ROOT / "rtl/files.f").read_text().splitlines()
for index, build in enumerate("abc"):
    top = f"build_{build}"
    wrapper = f"rtl/{top}.v"
    (ROOT / wrapper).write_text(
        f"module {top}(input wire clk, s1_n, s2_n, uart_rx_pin,\n"
        "               output wire uart_tx_pin, output wire [5:0] led_n);\n"
        f"    smartroom_top #(.BUILD({index})) controller(\n"
        "        .clk(clk), .s1_n(s1_n), .s2_n(s2_n), .uart_rx_pin(uart_rx_pin),\n"
        "        .uart_tx_pin(uart_tx_pin), .led_n(led_n));\nendmodule\n"
    )
    files = [(path, "verilog") for path in [*sources, wrapper]]
    files.extend([("rtl/tang_nano_9k.cst", "cst"), ("rtl/tang_nano_9k.sdc", "sdc")])
    entries = "".join(f'        <File path="{path}" type="file.{typ}" enable="1"/>\n' for path, typ in files)
    (ROOT / f"{top}.gprj").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE gowin-fpga-project>\n'
        "<Project>\n    <Template>FPGA</Template>\n    <Version>5</Version>\n"
        '    <Device name="GW1NR-9C" pn="GW1NR-LV9QN88PC6/I5">gw1nr9c-004</Device>\n'
        f"    <FileList>\n{entries}    </FileList>\n</Project>\n"
    )
    (ROOT / f"{top}.tcl").write_text(
        'cd [file dirname [file normalize [info script]]]\n'
        f'open_project {top}.gprj\nset_option -synthesis_tool gowinsynthesis\n'
        f'set_option -top_module {top}\nrun all\n'
    )

export = ROOT / "build"
export.mkdir(exist_ok=True)
(export / "build_c_single_file.v").write_text(
    "\n".join((ROOT / path).read_text() for path in [*sources, "rtl/build_c.v"])
)
