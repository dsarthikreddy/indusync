"""rvasm.py - tiny RV32I assembler + reference instruction-set simulator (ISS) for the EdgeSoC CPU cluster.
Usage: python rvasm.py prog.S out.mem      (writes one 32-bit hex word per line, for $readmemh)
Supported: lui auipc jal jalr beq bne blt bge bltu bgeu lw sw addi slti sltiu xori ori andi slli srli srai
           add sub sll slt sltu xor srl sra or and mret  + pseudo: li mv j nop  + directives: .org N"""
import sys, re
R = {f"x{i}": i for i in range(32)}
R.update(zero=0, ra=1, sp=2, gp=3, tp=4, t0=5, t1=6, t2=7, s0=8, s1=9, a0=10, a1=11, a2=12, a3=13, a4=14, a5=15,
         a6=16, a7=17, s2=18, s3=19, s4=20, s5=21, s6=22, s7=23, s8=24, s9=25, s10=26, s11=27, t3=28, t4=29, t5=30, t6=31)
OPI = {"addi": 0, "slti": 2, "sltiu": 3, "xori": 4, "ori": 6, "andi": 7}
SHI = {"slli": (1, 0), "srli": (5, 0), "srai": (5, 0x20)}
OPR = {"add": (0, 0), "sub": (0, 0x20), "sll": (1, 0), "slt": (2, 0), "sltu": (3, 0), "xor": (4, 0), "srl": (5, 0),
       "sra": (5, 0x20), "or": (6, 0), "and": (7, 0)}
BR = {"beq": 0, "bne": 1, "blt": 4, "bge": 5, "bltu": 6, "bgeu": 7}
def num(s, labels):
    s = s.strip()
    if s in labels: return labels[s]
    return int(s, 0)
def expand(line):
    m = line.split(None, 1); op = m[0]; a = [x.strip() for x in m[1].split(",")] if len(m) > 1 else []
    if op == "li":
        v = int(a[1], 0) & 0xFFFFFFFF
        if -2048 <= (v if v < 2**31 else v - 2**32) < 2048: return [f"addi {a[0]}, x0, {a[1]}"]
        lo = v & 0xFFF; lo = lo - 4096 if lo >= 2048 else lo; hi = ((v - lo) >> 12) & 0xFFFFF
        return [f"lui {a[0]}, {hi}", f"addi {a[0]}, {a[0]}, {lo}"]
    if op == "mv":  return [f"addi {a[0]}, {a[1]}, 0"]
    if op == "j":   return [f"jal x0, {a[0]}"]
    if op == "nop": return ["addi x0, x0, 0"]
    return [line]
def assemble(src):
    lines, labels, pc = [], {}, 0
    for raw in src.splitlines():
        l = raw.split("#")[0].strip()
        if not l: continue
        while ":" in l:
            lab, l = l.split(":", 1); labels[lab.strip()] = pc; l = l.strip()
        if not l: continue
        if l.startswith(".org"): pc = int(l.split()[1], 0); lines.append((pc, ".org")); continue
        for e in expand(l): lines.append((pc, e)); pc += 4
    mem = {}
    for pc, l in lines:
        if l == ".org": continue
        m = l.split(None, 1); op = m[0]; a = [x.strip() for x in m[1].split(",")] if len(m) > 1 else []
        def mo(s):
            mm = re.match(r"(-?\w+)\((\w+)\)", s); return num(mm.group(1), labels), R[mm.group(2)]
        if op == "lui":   w = ((num(a[1], labels) & 0xFFFFF) << 12) | (R[a[0]] << 7) | 0x37
        elif op == "auipc": w = ((num(a[1], labels) & 0xFFFFF) << 12) | (R[a[0]] << 7) | 0x17
        elif op in OPI: w = ((num(a[2], labels) & 0xFFF) << 20) | (R[a[1]] << 15) | (OPI[op] << 12) | (R[a[0]] << 7) | 0x13
        elif op in SHI: f3, f7 = SHI[op]; w = (f7 << 25) | ((num(a[2], labels) & 31) << 20) | (R[a[1]] << 15) | (f3 << 12) | (R[a[0]] << 7) | 0x13
        elif op in OPR: f3, f7 = OPR[op]; w = (f7 << 25) | (R[a[2]] << 20) | (R[a[1]] << 15) | (f3 << 12) | (R[a[0]] << 7) | 0x33
        elif op == "lw":  off, rs = mo(a[1]); w = ((off & 0xFFF) << 20) | (rs << 15) | (2 << 12) | (R[a[0]] << 7) | 0x03
        elif op == "sw":  off, rs = mo(a[1]); w = (((off >> 5) & 0x7F) << 25) | (R[a[0]] << 20) | (rs << 15) | (2 << 12) | ((off & 31) << 7) | 0x23
        elif op in BR:
            o = num(a[2], labels) - pc
            w = (((o >> 12) & 1) << 31) | (((o >> 5) & 0x3F) << 25) | (R[a[1]] << 20) | (R[a[0]] << 15) | (BR[op] << 12) | (((o >> 1) & 0xF) << 8) | (((o >> 11) & 1) << 7) | 0x63
        elif op == "jal":
            o = num(a[1], labels) - pc
            w = (((o >> 20) & 1) << 31) | (((o >> 1) & 0x3FF) << 21) | (((o >> 11) & 1) << 20) | (((o >> 12) & 0xFF) << 12) | (R[a[0]] << 7) | 0x6F
        elif op == "jalr": off, rs = mo(a[1]); w = ((off & 0xFFF) << 20) | (rs << 15) | (R[a[0]] << 7) | 0x67
        elif op == "mret": w = 0x30200073
        else: raise SystemExit(f"unknown instruction: {l}")
        mem[pc // 4] = w & 0xFFFFFFFF
    return mem, labels
def sx(v, b): return v - (1 << b) if v & (1 << (b - 1)) else v
def iss(mem, ram, steps=100000):
    """reference simulator: runs until 'jal x0, 0' (halt loop). ram: dict word_index -> value"""
    x = [0] * 32; pc = 0
    for _ in range(steps):
        i = mem.get(pc // 4, 0); op = i & 0x7F; rd = (i >> 7) & 31; f3 = (i >> 12) & 7; rs1 = (i >> 15) & 31; rs2 = (i >> 20) & 31; f7 = i >> 25
        a, b = x[rs1], x[rs2]; npc = pc + 4; v = None
        if i == 0x0000006F: return x, ram
        if op == 0x37: v = i & 0xFFFFF000
        elif op == 0x17: v = (pc + (i & 0xFFFFF000)) & 0xFFFFFFFF
        elif op == 0x6F:
            o = sx(((i >> 31) << 20) | (((i >> 12) & 0xFF) << 12) | (((i >> 20) & 1) << 11) | (((i >> 21) & 0x3FF) << 1), 21); v = npc; npc = pc + o
        elif op == 0x67: v = npc; npc = (a + sx(i >> 20, 12)) & ~1
        elif op == 0x63:
            o = sx(((i >> 31) << 12) | (((i >> 7) & 1) << 11) | (((i >> 25) & 0x3F) << 5) | (((i >> 8) & 0xF) << 1), 13)
            sa, sb = sx(a, 32), sx(b, 32)
            t = {0: a == b, 1: a != b, 4: sa < sb, 5: sa >= sb, 6: a < b, 7: a >= b}[f3]
            if t: npc = pc + o
        elif op == 0x03: v = ram.get(((a + sx(i >> 20, 12)) & 0xFFFFFFFF) // 4, 0)
        elif op == 0x23: ram[((a + sx(((i >> 25) << 5) | ((i >> 7) & 31), 12)) & 0xFFFFFFFF) // 4] = b
        elif op in (0x13, 0x33):
            im = sx(i >> 20, 12) & 0xFFFFFFFF if op == 0x13 else b; sh = (im & 31)
            alt = (f7 == 0x20)
            if f3 == 0: v = (a - b) if (op == 0x33 and alt) else (a + im)
            elif f3 == 1: v = a << sh
            elif f3 == 2: v = int(sx(a, 32) < sx(im, 32))
            elif f3 == 3: v = int(a < im)
            elif f3 == 4: v = a ^ im
            elif f3 == 5: v = (sx(a, 32) >> sh) if alt else (a >> sh)
            elif f3 == 6: v = a | im
            else: v = a & im
        if v is not None and rd: x[rd] = v & 0xFFFFFFFF
        pc = npc & 0xFFFFFFFF
    raise SystemExit("ISS: program did not halt")
if __name__ == "__main__":
    mem, _ = assemble(open(sys.argv[1]).read())
    n = max(mem) + 1 if mem else 1
    open(sys.argv[2], "w").write("\n".join(f"{mem.get(k, 0x00000013):08x}" for k in range(256)) + "\n")
    print(f"{sys.argv[1]}: {len(mem)} instructions -> {sys.argv[2]}")
