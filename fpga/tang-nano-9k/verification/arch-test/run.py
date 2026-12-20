import csv
import re
import subprocess
import sys
from pathlib import Path


def run(*args, timeout=30, **kwargs):
    return subprocess.run([str(arg) for arg in args], check=True, timeout=timeout, **kwargs)


root = Path.cwd()
adapter = root / "verification/arch-test"
suite = Path(sys.argv[1]) / "riscv-test-suite"
spike = Path(sys.argv[2])
results = root / "arch-results"
results.mkdir(exist_ok=True)
compiler = "riscv64-unknown-elf-"
simulators = {}
for mode, value in (("single", 0), ("pipeline", 1)):
    sim = results / f"{mode}.vvp"
    run("iverilog", "-g2012", "-s", "arch_test", f"-Parch_test.PIPELINED={value}",
        "-o", sim, root / "rtl/room_rv32i.v", adapter / "tb.sv")
    simulators[mode] = sim

sources = sorted((suite / "rv32i_m/I/src").glob("*.S"))
if len(sources) != 38:
    raise SystemExit(f"Expected 38 pinned RV32I test files, found {len(sources)}")


def prepare(src, folder, log):
    elf = folder / "test.elf"
    cases = sorted(set(re.findall(r"(?m)^\s*#ifdef\s+(TEST_CASE_\d+)\b", src.read_text())))
    if not cases:
        raise ValueError("No declared test cases")
    run(compiler + "gcc", "-march=rv32i", "-mabi=ilp32", "-DXLEN=32",
        "-nostdlib", "-static", "-Wl,--no-relax", "-T", adapter / "link.ld",
        "-I", adapter, "-I", suite / "env", *(f"-D{case}" for case in cases),
        "-o", elf, src, stdout=log, stderr=log)
    raw = folder / "test.bin"
    run(compiler + "objcopy", "-O", "binary", elf, raw)
    data = raw.read_bytes()
    data += b"\0" * (-len(data) % 4)
    if not 0 < len(data) <= 0x800000:
        raise ValueError(f"Test program exceeds simulated memory: {len(data)} bytes")
    image = folder / "test.mem"
    image.write_text("".join(f"{int.from_bytes(data[i:i+4], 'little'):08x}\n"
                             for i in range(0, len(data), 4)))
    symbols = {}
    for line in run(compiler + "nm", elf, capture_output=True, text=True).stdout.splitlines():
        fields = line.split()
        if len(fields) == 3:
            symbols[fields[2]] = int(fields[0], 16)
    if not 0x80000000 <= symbols["begin_signature"] < symbols["end_signature"] <= 0x80800000:
        raise ValueError("Invalid or empty signature region")
    return elf, image, len(data) // 4, symbols


failures = 0
with (results / "pass-fail.tsv").open("w", newline="") as report:
    writer = csv.writer(report, delimiter="\t")
    writer.writerow(("test", "core", "result", "details"))
    for src in sources:
        folder = results / src.stem
        folder.mkdir(exist_ok=True)
        try:
            with (folder / "reference.log").open("w") as log:
                elf, image, words, symbols = prepare(src, folder, log)
                reference = folder / "spike.signature"
                run(spike, "--isa=rv32i_zicsr", "-m0x7ffff000:0x801000",
                    "--instructions=100000", "--log-commits",
                    f"+signature={reference}", "+signature-granularity=4", elf,
                    timeout=10, stdout=log, stderr=log)
                completion = f"mem 0x{symbols['tohost']:08x} 0x00000001"
                if completion not in (folder / "reference.log").read_text():
                    raise ValueError("Spike did not reach the tohost completion store")
                expected = reference.read_text().lower().split()
                if len(expected) != (symbols["end_signature"] - symbols["begin_signature"]) // 4:
                    raise ValueError("Spike signature size differs from ELF metadata")
        except (OSError, KeyError, ValueError, subprocess.SubprocessError) as error:
            failures += 2
            for mode in simulators:
                writer.writerow((src.stem, mode, "ERROR", f"reference setup: {error}"))
            print(f"ERROR {src.stem}: reference setup: {error}", flush=True)
            continue
        for mode, sim in simulators.items():
            actual_path = folder / f"{mode}.signature"
            log_path = folder / f"{mode}.log"
            try:
                with log_path.open("w") as log:
                    run("vvp", sim, f"+image={image}", f"+output={actual_path}", f"+words={words}",
                        f"+begin={symbols['begin_signature']:x}", f"+end={symbols['end_signature']:x}",
                        f"+entry={symbols['rvtest_entry_point']:x}", f"+tohost={symbols['tohost']:x}",
                        stdout=log, stderr=log)
                actual = actual_path.read_text().lower().split()
                if len(actual) != len(expected):
                    raise ValueError(f"signature length core={len(actual)}, Spike={len(expected)}")
                for i, (got, want) in enumerate(zip(actual, expected)):
                    if got != want:
                        raise ValueError(f"signature word {i}: core={got}, Spike={want}")
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                failures += 1
                detail = str(error) if isinstance(error, ValueError) else log_path.read_text().strip()
                writer.writerow((src.stem, mode, "FAIL", detail))
                print(f"FAIL {src.stem} {mode}: {detail}", flush=True)
            else:
                writer.writerow((src.stem, mode, "PASS", f"{len(expected)} signature words"))
                print(f"PASS {src.stem} {mode}: {len(expected)} words", flush=True)
        report.flush()
total = len(sources) * len(simulators)
print(f"{total - failures}/{total} architecture test runs passed")
sys.exit(bool(failures))
