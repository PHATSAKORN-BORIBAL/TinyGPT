#!/usr/bin/env python3
"""Instruction-set simulator for TinyRV32X, written from the specification.

It is the reference model for the random differential tests: it shares NO code with
the RTL (only the instruction table in isa.py, which is checked against the GNU
assembler).  It implements the same memory map and trap rules as the CPU:

  instruction memory: byte address 0 up (reads beyond it return 0 = illegal)
  data memory:        0x1000_0000 + 64 KiB      I/O: 0x2000_0000 (+0 PUTCHAR, +4 EXIT)

A trapping instruction has no effect; the PC stays on it and the simulation stops
with `cause` set (1 illegal, 2 fetch misaligned, 3 data misaligned, 4 access fault).
A word store to EXIT stops the simulation with exited = True.

    rv_iss.py prog.hex [--max N]      run a $readmemh image and print the I/O output
"""
import argparse
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isa

M = 0xFFFFFFFF
DMEM_BASE = 0x10000000
IO_BASE = 0x20000000
TRAP_ILLEGAL, TRAP_FETCH_MISALIGNED, TRAP_DATA_MISALIGNED, TRAP_ACCESS_FAULT = 1, 2, 3, 4


def s32(x):
    x &= M
    return x - (1 << 32) if x >> 31 else x


def load_hex(path, depth):
    """Parse a $readmemh file (words, @address markers, // comments) into a list of `depth` words."""
    mem = [0] * depth
    addr = 0
    for line in open(path):
        line = line.split("//")[0].strip()
        for tok in line.split():
            if tok.startswith("@"):
                addr = int(tok[1:], 16)
            else:
                mem[addr] = int(tok, 16)
                addr += 1
    return mem


def alu(name, a, b):
    """Result of a base R-type / OP-IMM operation (b = rs2 value or immediate, both as 32-bit)."""
    sh = b & 31
    if name in ("add", "addi"):
        return (a + b) & M
    if name == "sub":
        return (a - b) & M
    if name in ("and", "andi"):
        return a & b
    if name in ("or", "ori"):
        return a | b
    if name in ("xor", "xori"):
        return a ^ b
    if name in ("slt", "slti"):
        return int(s32(a) < s32(b))
    if name in ("sltu", "sltiu"):
        return int(a < b)
    if name in ("sll", "slli"):
        return (a << sh) & M
    if name in ("srl", "srli"):
        return a >> sh
    if name in ("sra", "srai"):
        return (s32(a) >> sh) & M
    raise KeyError(name)


def muldiv(name, a, b):
    sa, sb = s32(a), s32(b)
    if name == "mul":
        return (sa * sb) & M
    if name == "mulh":
        return ((sa * sb) >> 32) & M
    if name == "mulhsu":
        return ((sa * b) >> 32) & M
    if name == "mulhu":
        return ((a * b) >> 32) & M
    if name == "divu":
        return M if b == 0 else a // b
    if name == "remu":
        return a if b == 0 else a % b
    if name == "div":
        if b == 0:
            return M
        if sa == -(1 << 31) and sb == -1:
            return a
        q = abs(sa) // abs(sb)
        return (-q if (sa < 0) != (sb < 0) else q) & M
    if name == "rem":
        if b == 0:
            return a
        if sa == -(1 << 31) and sb == -1:
            return 0
        q = abs(sa) // abs(sb)
        q = -q if (sa < 0) != (sb < 0) else q
        return (sa - q * sb) & M
    raise KeyError(name)


class ISS:
    def __init__(self, imem, imem_words=4096, dmem_words=16384, reset_pc=0, dmem_init=None):
        self.imem = list(imem) + [0] * (imem_words - len(imem))
        self.imem_words = imem_words
        self.dmem_words = dmem_words
        self.dmem = list(dmem_init) + [0] * (dmem_words - len(dmem_init)) if dmem_init else [0] * dmem_words
        self.x = [0] * 32
        self.pc = reset_pc
        self.cause = 0
        self.exited = False
        self.exit_code = None
        self.io_count = 0
        self.io_sum = 0
        self.out = bytearray()
        self.steps = 0
        self._dec = {}

    # ---- memory ----------------------------------------------------------
    def _in_dmem(self, a):
        return DMEM_BASE <= a < DMEM_BASE + 4 * self.dmem_words

    def _load(self, a, size, unsigned):
        w = self.dmem[(a - DMEM_BASE) >> 2]
        sh = (a & 3) * 8
        if size == 4:
            return w
        v = (w >> sh) & (0xFF if size == 1 else 0xFFFF)
        if not unsigned:
            v = isa.sext(v, 8 * size) & M
        return v

    def _store(self, a, size, v):
        i = (a - DMEM_BASE) >> 2
        if size == 4:
            self.dmem[i] = v & M
            return
        sh = (a & 3) * 8
        mask = (0xFF if size == 1 else 0xFFFF) << sh
        self.dmem[i] = (self.dmem[i] & ~mask & M) | ((v << sh) & mask)

    # ---- one instruction -------------------------------------------------
    def step(self):
        """Execute one instruction. Returns False when the simulation has stopped."""
        if self.cause or self.exited:
            return False
        pc = self.pc
        w = self.imem[pc >> 2] if pc < 4 * self.imem_words else 0
        name = self._dec.get(w)
        if name is None:
            name = isa.decode(w) or ""
            self._dec[w] = name
        if not name:
            self.cause = TRAP_ILLEGAL
            return False
        x = self.x
        rd, rs1, rs2 = (w >> 7) & 31, (w >> 15) & 31, (w >> 20) & 31
        a, b = x[rs1], x[rs2]
        nxt = pc + 4
        wr = None                                    # value written to rd
        if name in isa.R_TYPE:
            wr = muldiv(name, a, b) if isa.R_TYPE[name][0] == 1 else alu(name, a, b)
        elif name in isa.I_ALU:
            wr = alu(name, a, isa.imm_i(w) & M)
        elif name in isa.SHIFT_I:
            wr = alu(name, a, (w >> 20) & 31)
        elif name == "lui":
            wr = isa.imm_u(w) & M
        elif name == "auipc":
            wr = (pc + isa.imm_u(w)) & M
        elif name in isa.LOADS:
            addr = (a + isa.imm_i(w)) & M
            size = {"lb": 1, "lbu": 1, "lh": 2, "lhu": 2, "lw": 4}[name]
            if addr & (size - 1):
                self.cause = TRAP_DATA_MISALIGNED
                return False
            if not self._in_dmem(addr):
                self.cause = TRAP_ACCESS_FAULT
                return False
            wr = self._load(addr, size, name in ("lbu", "lhu"))
        elif name in isa.STORES:
            addr = (a + isa.imm_s(w)) & M
            size = {"sb": 1, "sh": 2, "sw": 4}[name]
            if addr & (size - 1):
                self.cause = TRAP_DATA_MISALIGNED
                return False
            if self._in_dmem(addr):
                self._store(addr, size, b)
            elif size == 4 and IO_BASE <= addr < IO_BASE + 8:
                self.io_count += 1
                self.io_sum = (self.io_sum + b) & M
                if addr == IO_BASE:
                    self.out.append(b & 0xFF)
                else:
                    self.exited = True
                    self.exit_code = b
            else:
                self.cause = TRAP_ACCESS_FAULT
                return False
        elif name in isa.BRANCHES:
            sa, sb = s32(a), s32(b)
            taken = {"beq": a == b, "bne": a != b, "blt": sa < sb, "bge": sa >= sb,
                     "bltu": a < b, "bgeu": a >= b}[name]
            if taken:
                nxt = (pc + isa.imm_b(w)) & M
        elif name == "jal":
            wr, nxt = (pc + 4) & M, (pc + isa.imm_j(w)) & M
        elif name == "jalr":
            wr, nxt = (pc + 4) & M, ((a + isa.imm_i(w)) & M) & ~1
        if nxt != pc + 4 and nxt & 2:                      # taken control transfer to a non-4-aligned address
            self.cause = TRAP_FETCH_MISALIGNED
            return False
        if wr is not None and rd:
            x[rd] = wr & M
        self.pc = nxt & M
        self.steps += 1
        return True

    def run(self, max_steps=1_000_000):
        while self.steps < max_steps and self.step():
            pass
        return self

    # ---- state in the layout used by tb_rand ------------------------------
    def state_words(self, dmem_dump=256):
        return (list(self.x) + [self.pc, self.cause, int(self.exited), self.io_count, self.io_sum]
                + self.dmem[:dmem_dump])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("hex")
    ap.add_argument("--dmem", help="data memory image (hex)")
    ap.add_argument("--max", type=int, default=100_000_000)
    a = ap.parse_args()
    iss = ISS(load_hex(a.hex, 4096), dmem_init=load_hex(a.dmem, 16384) if a.dmem else None)
    iss.run(a.max)
    sys.stdout.write(iss.out.decode("latin-1"))
    print(f"[iss] {iss.steps} instructions, exited={iss.exited} code={iss.exit_code} cause={iss.cause} pc=0x{iss.pc:08x}",
          file=sys.stderr)


if __name__ == "__main__":
    main()
