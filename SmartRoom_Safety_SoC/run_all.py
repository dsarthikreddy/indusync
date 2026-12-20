"""Check local tooling, run XSim, then build the three Gowin variants."""

import argparse
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
GOWIN = Path("C:/Gowin/Gowin_V1.9.11.03_Education_x64/IDE/bin/gw_sh.exe")
VIVADO = Path("C:/AMDDesignTools/2026.1/Vivado/bin")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tools-only", action="store_true")
    args = parser.parse_args()
    for name in ("python", "git", "iverilog", "vvp", "yosys", "verilator"):
        print(f"{name}  {shutil.which(name) or 'absent from PATH'}")
    print(f"gw_sh  {GOWIN if GOWIN.is_file() else 'missing'}")
    print(f"XSim  {VIVADO if (VIVADO / 'xsim.bat').is_file() else 'missing'}")
    if args.tools_only:
        return
    if not GOWIN.is_file() or not (VIVADO / "xsim.bat").is_file():
        parser.exit(1, "A required FPGA tool could not be located.\n")
    for script in ("test.ps1", "build.ps1"):
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script],
            cwd=ROOT,
        )
        if result.returncode:
            sys.exit(result.returncode)


if __name__ == "__main__":
    main()
