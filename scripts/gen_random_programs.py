#!/usr/bin/env python3
"""Generate random test programs and their expected final state.

    gen_random_programs.py OUTDIR [N] [SEED]

For every program k it writes OUTDIR/pK.S (assembly), OUTDIR/pK.hex (machine code from
the GNU assembler) and OUTDIR/pK.exp (final state from the instruction-set simulator
in rv_iss.py).  tb/tb_rand.sv runs every pK.hex on the RTL and compares the whole
final state (all registers, pc, trap cause, 256 data words, I/O activity).

Programs are straight-line code with FORWARD-only control flow, so they always
terminate.  They exercise every one of the 45 instructions, edge-case operand
values (0, 1, -1, INT_MIN, INT_MAX), sub-word loads and stores, JAL/JALR, and about
a third of them end in a deliberate trap of every kind.
"""
import os
import random
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isa
import rv_iss

AS = "riscv64-unknown-elf-as"
OBJCOPY = "riscv64-unknown-elf-objcopy"
BIN2HEX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "bin2hex.py")

SPECIAL = [0, 1, 0xFFFFFFFF, 0x80000000, 0x7FFFFFFF, 0x0000FFFF, 0xFFFF0000, 0x80, 0xFFFFFF80, 0x7F, 2, 31, 32, 0x55555555, 0xAAAAAAAA]
SCRATCH = 31        # holds DMEM_BASE + 0x100
IOBASE = 30         # holds the I/O base
FREE = list(range(1, 30))


def li_lines(rd, val):
    val &= 0xFFFFFFFF
    lo = isa.sext(val, 12)
    hi = ((val - lo) >> 12) & 0xFFFFF
    out = [f"lui x{rd}, {hi}"]
    if lo:
        out.append(f"addi x{rd}, x{rd}, {lo}")
    return out


class Gen:
    def __init__(self, rng):
        self.r = rng

    def reg(self):
        return self.r.choice(FREE + [0, 0])          # sources: x0..x29

    def rd(self):
        return 0 if self.r.random() < 0.04 else self.r.choice(FREE)

    def simple(self):
        """One non-control-flow instruction."""
        r = self.r
        k = r.random()
        if k < 0.30:                                    # R-type incl. M
            n = r.choice(list(isa.R_TYPE))
            return [f"{n} x{self.rd()}, x{self.reg()}, x{self.reg()}"]
        if k < 0.48:
            n = r.choice(list(isa.I_ALU))
            imm = r.choice([0, 1, -1, 2047, -2048, r.randrange(-2048, 2048), r.randrange(-2048, 2048)])
            return [f"{n} x{self.rd()}, x{self.reg()}, {imm}"]
        if k < 0.56:
            n = r.choice(list(isa.SHIFT_I))
            return [f"{n} x{self.rd()}, x{self.reg()}, {r.choice([0, 1, 31, r.randrange(32)])}"]
        if k < 0.61:
            n = r.choice(["lui", "auipc"])
            return [f"{n} x{self.rd()}, {r.choice([0, 1, 0xFFFFF, 0x80000, r.randrange(1 << 20)])}"]
        if k < 0.78:                                    # load from the scratch window
            n = r.choice(list(isa.LOADS))
            size = {"lb": 1, "lbu": 1, "lh": 2, "lhu": 2, "lw": 4}[n]
            off = r.randrange(-256 // size, 256 // size) * size
            return [f"{n} x{self.rd()}, {off}(x{SCRATCH})"]
        if k < 0.94:                                    # store to the scratch window
            n = r.choice(list(isa.STORES))
            size = {"sb": 1, "sh": 2, "sw": 4}[n]
            off = r.randrange(-256 // size, 256 // size) * size
            return [f"{n} x{self.reg()}, {off}(x{SCRATCH})"]
        return [f"sw x{self.reg()}, 0(x{IOBASE})"]      # PUTCHAR

    def control(self):
        r = self.r
        k = r.random()
        if k < 0.60:                                    # forward conditional branch over 1..3 instructions
            skip = r.randrange(1, 4)
            n = r.choice(list(isa.BRANCHES))
            a, b = self.reg(), self.reg()
            if r.random() < 0.2:
                b = a                                   # equal operands: taken / not taken deterministically
            lines = [f"{n} x{a}, x{b}, .+{4 * (skip + 1)}"]
            for _ in range(skip):
                lines += self.simple()[:1]
            return lines
        if k < 0.80:                                    # JAL over 1 or 2 instructions
            skip = r.randrange(1, 3)
            lines = [f"jal x{self.rd()}, .+{4 * (skip + 1)}"]
            for _ in range(skip):
                lines += self.simple()[:1]
            return lines
        t, rl = r.choice(FREE), self.rd()               # JALR to the instruction after the skipped one
        return [f"auipc x{t}, 0", f"addi x{t}, x{t}, {16 + r.randrange(2)}", f"jalr x{rl}, 0(x{t})",
                *self.simple()[:1]]

    def body(self, n):
        lines = []
        while len(lines) < n:
            lines += self.control() if self.r.random() < 0.15 else self.simple()
        return lines

    def tail(self):
        """A deliberate trap, or the EXIT store."""
        r = self.r
        if r.random() < 0.65:
            return ["sw x0, 4(x30)"]
        choices = [
            [".word 0x00000000"], [".word 0xffffffff"], ["ecall"], ["ebreak"], ["fence"], [".word 0x00000001"],
            [".word 0x00001073"],                                   # csrrw-style SYSTEM word
            [".word 0x02002033 | (0x7f << 25)"], [".word 0x40001033"],  # reserved R-type funct7
            [".word 0x02001013"],                                   # SLLI with funct7 != 0
            [".word 0x00001067"],                                   # JALR with funct3 != 0
            ["lw x1, 1(x31)"], ["lw x1, 2(x31)"], ["lh x1, 1(x31)"], ["lhu x1, 3(x31)"],
            ["sw x2, 2(x31)"], ["sh x2, 1(x31)"],
            ["lw x1, 0(x0)"], ["sw x1, 0(x0)"], ["lb x1, 4(x0)"],            # instruction-memory region
            ["lb x1, 0(x30)"], ["lw x1, 4(x30)"], ["sb x1, 0(x30)"], ["sh x1, 0(x30)"],   # I/O: loads, sub-word
            ["sw x1, 8(x30)"], ["sw x1, 0x400(x30)"],                            # beyond the I/O block
            ["lui x5, 0x10010", "lw x1, 0(x5)"], ["lui x5, 0x0fff0", "sb x1, 0(x5)"],    # just past / before the RAM
            ["jal x1, .+6"], ["jalr x1, 2(x0)"], ["beq x0, x0, .+6"], ["bne x3, x4, .+10"], ["jal x0, .+2"],
        ]
        return r.choice(choices)

    def program(self):
        r = self.r
        lines = [".option norvc", ".text",
                 f"lui x{SCRATCH}, 0x10000", f"addi x{SCRATCH}, x{SCRATCH}, 0x100", f"lui x{IOBASE}, 0x20000",
                 "addi x2, x0, -1", "lui x3, 0x80000", "lui x4, 0x80000", "addi x4, x4, -1", "addi x5, x0, 1"]
        for rg in range(6, 30):
            lines += li_lines(rg, r.choice(SPECIAL) if r.random() < 0.35 else r.getrandbits(32))
        lines += self.body(r.randrange(60, 260))
        lines += self.tail()
        return lines


def main():
    outdir = sys.argv[1]
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 300
    seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    os.makedirs(outdir, exist_ok=True)
    traps = 0
    classes = set()
    for k in range(n):
        rng = random.Random(seed * 1_000_003 + k)
        lines = Gen(rng).program()
        base = os.path.join(outdir, f"p{k}")
        open(base + ".S", "w").write("\n".join(lines) + "\n")
        subprocess.run([AS, "-march=rv32im", "-mabi=ilp32", "-mno-relax", base + ".S", "-o", base + ".o"], check=True)
        subprocess.run([OBJCOPY, "-O", "binary", "-j", ".text", base + ".o", base + ".bin"], check=True)
        subprocess.run([sys.executable, BIN2HEX, base + ".bin", base + ".hex", "--words", "4096"], check=True)
        for ext in (".o", ".bin"):
            os.remove(base + ext)
        iss = rv_iss.ISS(rv_iss.load_hex(base + ".hex", 4096)).run(20000)
        assert iss.exited or iss.cause, f"{base}: did not terminate"
        traps += bool(iss.cause)
        classes.add(iss.cause)
        with open(base + ".exp", "w") as f:
            for v in iss.state_words():
                f.write(f"{v:08x}\n")
    print(f"generated {n} programs in {outdir} ({traps} end in a trap; trap causes seen: {sorted(classes)})")


if __name__ == "__main__":
    main()
