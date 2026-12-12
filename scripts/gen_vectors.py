#!/usr/bin/env python3
"""Generate test vectors for the unit testbenches from Python reference models.

The reference models are plain Python integer arithmetic written from the RISC-V
specification (independent of the RTL).  Output files (one 32-bit hex word per line,
read with $readmemh) go to tb/data/:

  alu_vectors.hex      4 words per vector: op, a, b, expected result
  muldiv_vectors.hex   4 words per vector: op, a, b, expected result
  decoder_expect.hex   one word per (opcode[6:0], funct3, funct7): expected insn code, index = {funct7,funct3,opcode}
  immgen_vectors.hex   3 words per vector: instruction word, imm_sel, expected immediate
  mem_vectors.hex      6 words per operation: kind(0=load,1=store), size, unsigned, address, data, expected load value
  decoder_random.hex   2 words per vector: instruction word, expected insn code (0 = illegal); valid words, bit-flipped valid words, random words
  control_expect.hex   3 words per insn code 0..63: expected control word, care mask, (unused)
  map_vectors.hex      7 words per vector: address, size, is_store, exp sel_dmem, exp io_store, exp misaligned, exp access_fault
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isa
import rv_iss

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tb", "data")
M = 0xFFFFFFFF
EDGE = [0, 1, 2, 3, 0x7F, 0x80, 0xFF, 0x7FFF, 0x8000, 0xFFFF, 0x10000, 0x7FFFFFFF, 0x80000000, 0x80000001,
        0xFFFFFFFE, 0xFFFFFFFF, 0x55555555, 0xAAAAAAAA, 0x0000FFFF, 0xFFFF0000, 31, 32, 33, 0xFFFFFFE0]

# insn code numbering used by the RTL package (tinyrv32x_pkg::insn_e)
INSN_CODE = {n: i + 1 for i, n in enumerate(
    ["add", "sub", "sll", "slt", "sltu", "xor", "srl", "sra", "or", "and",
     "mul", "mulh", "mulhsu", "mulhu", "div", "divu", "rem", "remu",
     "addi", "slti", "sltiu", "xori", "ori", "andi", "slli", "srli", "srai",
     "lui", "auipc", "lb", "lh", "lw", "lbu", "lhu", "sb", "sh", "sw",
     "beq", "bne", "blt", "bge", "bltu", "bgeu", "jal", "jalr"])}
assert len(INSN_CODE) == 45 and set(INSN_CODE) == set(isa.NAMES)


def pairs(rng, n):
    out = [(a, b) for a in EDGE for b in EDGE]
    out += [(rng.getrandbits(32), rng.getrandbits(32)) for _ in range(n)]
    out += [(rng.getrandbits(32), rng.choice(EDGE)) for _ in range(n // 4)]
    out += [(rng.choice(EDGE), rng.getrandbits(32)) for _ in range(n // 4)]
    return out


def write(name, words, capacity=None):
    """Write one $readmemh word per line.

    capacity: number of words the testbench's array holds.  Icarus warns when a file is
    shorter than the array it loads into, so a short file is closed with an address marker
    plus one zero word at capacity-1 (the words in between stay unwritten, i.e. x, which
    the testbenches use to find the end of the data)."""
    with open(os.path.join(OUT, name), "w") as f:
        f.writelines(f"{w & M:08x}\n" for w in words)
        if capacity is not None:
            assert len(words) < capacity, (name, len(words), capacity)
            f.write(f"@{capacity - 1:x}\n{0:08x}\n")
    return len(words)


def gen_alu(rng):
    # op codes of tinyrv32x_pkg::alu_op_e
    ops = {0: "add", 1: "sub", 2: "and", 3: "or", 4: "xor", 5: "slt", 6: "sltu", 7: "sll", 8: "srl", 9: "sra"}
    words = []
    n = 0
    for a, b in pairs(rng, 1500):
        for code, name in ops.items():
            words += [code, a, b, rv_iss.alu(name, a, b)]
            n += 1
    return write("alu_vectors.hex", words, capacity=4*40000), n


def gen_muldiv(rng):
    ops = ["mul", "mulh", "mulhsu", "mulhu", "div", "divu", "rem", "remu"]       # funct3 order = md_op_e order
    words = []
    n = 0
    for a, b in pairs(rng, 2500):
        for code, name in enumerate(ops):
            words += [code, a, b, rv_iss.muldiv(name, a, b)]
            n += 1
    return write("muldiv_vectors.hex", words, capacity=4*50000), n


def gen_decoder():
    table = [0] * (1 << 17)
    for idx in range(1 << 17):
        opcode, funct3, funct7 = idx & 0x7F, (idx >> 7) & 7, idx >> 10
        # fields not looked at by the decoder (rd, rs1, rs2) are set to a fixed non-trivial pattern
        word = (funct7 << 25) | (0x15 << 20) | (0x0A << 15) | (funct3 << 12) | (0x07 << 7) | opcode
        name = isa.decode(word)
        # for formats without funct3 / funct7 (U, J) every combination of those bits is the same instruction
        table[idx] = INSN_CODE[name] if name else 0
    return write("decoder_expect.hex", table), sum(1 for v in table if v)


def gen_immgen(rng):
    # imm_sel codes of tinyrv32x_pkg::imm_sel_e: I=0 S=1 B=2 J=3 U=4
    words = []
    n = 0

    def add(word, sel, imm):
        nonlocal n
        words.extend([word, sel, imm & M])
        n += 1

    for _ in range(3000):
        imm = rng.choice([0, 1, -1, 2047, -2048, rng.randrange(-2048, 2048)])
        rd, rs1 = rng.randrange(32), rng.randrange(32)
        add(isa.enc_i("addi", rd, rs1, imm), 0, imm)
        imm = rng.choice([0, 1, -1, 2047, -2048, rng.randrange(-2048, 2048)])
        add(isa.enc_s("sw", rs1, rd, imm), 1, imm)
        imm = rng.choice([0, 2, -2, 4094, -4096, rng.randrange(-2048, 2048) * 2])
        add(isa.enc_b("beq", rs1, rd, imm), 2, imm)
        imm = rng.choice([0, 2, -2, (1 << 20) - 2, -(1 << 20), rng.randrange(-(1 << 19), 1 << 19) * 2])
        add(isa.enc_j(rd, imm), 3, imm)
        u = rng.choice([0, 1, 0xFFFFF, 0x80000, 0x7FFFF, rng.randrange(1 << 20)])
        add(isa.enc_u("lui", rd, u), 4, u << 12)
    return write("immgen_vectors.hex", words, capacity=3*20000), n


def gen_mem(rng):
    """Operations on a 64-word RAM that starts zeroed; expected values from a Python byte-array model."""
    ram = bytearray(64 * 4)
    words = []
    n = 0
    for _ in range(6000):
        kind = rng.choice([0, 1, 1])
        size = rng.choice([1, 2, 4])
        unsigned = rng.randrange(2)
        addr = rng.randrange(64 * 4) & ~(size - 1)                        # aligned, inside the RAM
        data = rng.getrandbits(32)
        if kind == 1:
            for i in range(size):
                ram[addr + i] = (data >> (8 * i)) & 0xFF
            exp = 0
        else:
            raw = int.from_bytes(ram[addr:addr + size], "little")
            exp = raw if (unsigned or size == 4) else isa.sext(raw, 8 * size) & M
        words += [kind, {1: 0, 2: 1, 4: 2}[size], unsigned, addr, data, exp]
        n += 1
    return write("mem_vectors.hex", words, capacity=6*7000), n


def gen_decoder_random(rng):
    words = []
    n = 0
    cases = []
    for name in isa.NAMES:                       # random operands of every valid instruction
        for _ in range(300):
            w = (isa.TABLE[name][0] | (rng.getrandbits(32) & ~isa.TABLE[name][1])) & M
            cases.append(w)
    valid = list(cases)
    for w in valid:                              # every single-bit flip of 1 in 6 valid words: mostly reserved encodings
        if rng.random() < 1 / 6:
            cases += [w ^ (1 << b) for b in range(32)]
    cases += [rng.getrandbits(32) for _ in range(40000)]
    for w in cases:
        name = isa.decode(w)
        words += [w, INSN_CODE[name] if name else 0]
        n += 1
    return write("decoder_random.hex", words, capacity=2*130000), n


# Expected control signals, written from the meaning of each instruction (care mask: 1 = the
# signal matters for that instruction; don't-care signals are not checked).
# Field layout of the packed word -- must match tb_control_unit.sv:
#   reg_write[0] a_sel[2:1] src_imm[3] alu_op[7:4] md_op[10:8] imm_sel[13:11] mem_read[14] mem_write[15]
#   mem_size[17:16] mem_unsigned[18] wb_sel[20:19] branch[21] br_use_zero[22] br_invert[23] jump[24] jalr[25]
F = dict(reg_write=(0, 1), a_sel=(1, 2), src_imm=(3, 1), alu_op=(4, 4), md_op=(8, 3), imm_sel=(11, 3),
         mem_read=(14, 1), mem_write=(15, 1), mem_size=(16, 2), mem_unsigned=(18, 1), wb_sel=(19, 2),
         branch=(21, 1), br_use_zero=(22, 1), br_invert=(23, 1), jump=(24, 1), jalr=(25, 1))
ALU = dict(add=0, sub=1, and_=2, or_=3, xor=4, slt=5, sltu=6, sll=7, srl=8, sra=9)
A_RS1, A_PC, A_ZERO = 0, 1, 2
IMM = dict(I=0, S=1, B=2, J=3, U=4)
WB = dict(alu=0, mem=1, pc4=2, md=3)
SZ = dict(b=0, h=1, w=2)
MD = dict(mul=0, mulh=1, mulhsu=2, mulhu=3, div=4, divu=5, rem=6, remu=7)


def pack(care_all_side_effects=True, **kw):
    val = mask = 0
    side = dict(reg_write=0, mem_read=0, mem_write=0, branch=0, jump=0, jalr=0)
    if care_all_side_effects:
        for k, v in side.items():
            kw.setdefault(k, v)
    for k, v in kw.items():
        lo, w = F[k]
        val |= v << lo
        mask |= ((1 << w) - 1) << lo
    return val, mask


def gen_control():
    exp = {0: pack()}                                              # illegal: no side effects at all
    alu_names = {"add": "add", "sub": "sub", "sll": "sll", "slt": "slt", "sltu": "sltu", "xor": "xor", "srl": "srl",
                 "sra": "sra", "or": "or_", "and": "and_"}
    for n, a in alu_names.items():
        exp[INSN_CODE[n]] = pack(reg_write=1, a_sel=A_RS1, src_imm=0, alu_op=ALU[a], wb_sel=WB["alu"])
    for n, a in (("addi", "add"), ("slti", "slt"), ("sltiu", "sltu"), ("xori", "xor"), ("ori", "or_"), ("andi", "and_"),
                 ("slli", "sll"), ("srli", "srl"), ("srai", "sra")):
        exp[INSN_CODE[n]] = pack(reg_write=1, a_sel=A_RS1, src_imm=1, alu_op=ALU[a], imm_sel=IMM["I"], wb_sel=WB["alu"])
    for n, m in (("mul", "mul"), ("mulh", "mulh"), ("mulhsu", "mulhsu"), ("mulhu", "mulhu"),
                 ("div", "div"), ("divu", "divu"), ("rem", "rem"), ("remu", "remu")):
        exp[INSN_CODE[n]] = pack(reg_write=1, wb_sel=WB["md"], md_op=MD[m])
    exp[INSN_CODE["lui"]] = pack(reg_write=1, a_sel=A_ZERO, src_imm=1, alu_op=ALU["add"], imm_sel=IMM["U"], wb_sel=WB["alu"])
    exp[INSN_CODE["auipc"]] = pack(reg_write=1, a_sel=A_PC, src_imm=1, alu_op=ALU["add"], imm_sel=IMM["U"], wb_sel=WB["alu"])
    for n, (sz, uns) in (("lb", ("b", 0)), ("lh", ("h", 0)), ("lw", ("w", 0)), ("lbu", ("b", 1)), ("lhu", ("h", 1))):
        kw = dict(reg_write=1, a_sel=A_RS1, src_imm=1, alu_op=ALU["add"], imm_sel=IMM["I"], mem_read=1, wb_sel=WB["mem"], mem_size=SZ[sz])
        if sz != "w":
            kw["mem_unsigned"] = uns
        exp[INSN_CODE[n]] = pack(**kw)
    for n, sz in (("sb", "b"), ("sh", "h"), ("sw", "w")):
        exp[INSN_CODE[n]] = pack(a_sel=A_RS1, src_imm=1, alu_op=ALU["add"], imm_sel=IMM["S"], mem_write=1, mem_size=SZ[sz])
    for n, (a, zero, inv) in (("beq", ("sub", 1, 0)), ("bne", ("sub", 1, 1)), ("blt", ("slt", 0, 0)),
                              ("bge", ("slt", 0, 1)), ("bltu", ("sltu", 0, 0)), ("bgeu", ("sltu", 0, 1))):
        exp[INSN_CODE[n]] = pack(a_sel=A_RS1, src_imm=0, alu_op=ALU[a], imm_sel=IMM["B"], branch=1, br_use_zero=zero, br_invert=inv)
    exp[INSN_CODE["jal"]] = pack(reg_write=1, imm_sel=IMM["J"], wb_sel=WB["pc4"], jump=1)
    exp[INSN_CODE["jalr"]] = pack(reg_write=1, a_sel=A_RS1, src_imm=1, alu_op=ALU["add"], imm_sel=IMM["I"], wb_sel=WB["pc4"], jalr=1)
    for code in range(46, 64):                                      # undefined codes behave like ILLEGAL
        exp[code] = exp[0]
    assert set(exp) == set(range(64)), sorted(set(range(64)) - set(exp))
    words = []
    for code in range(64):
        v, m = exp[code]
        words += [v, m, 0]
    return write("control_expect.hex", words), 64


def gen_map(rng):
    """Model of memory_map for DMEM_BASE = 0x1000_0000, 64 words of RAM, IO_BASE = 0x2000_0000."""
    base, words, io = 0x10000000, 64, 0x20000000
    addrs = [0, 4, 0x0FFFFFFC, 0x0FFFFFFF, base - 1, base, base + 1, base + 2, base + 3, base + 4, base + 254, base + 255,
             base + 256, base + 257, base + 260, io - 4, io, io + 1, io + 2, io + 3, io + 4, io + 5, io + 6, io + 7, io + 8,
             io + 12, io + 0x400, 0x7FFFFFFC, 0x80000000, 0xFFFFFFFC, 0xFFFFFFFF, base + 0x10000, 0x10010000]
    addrs += [rng.getrandbits(32) for _ in range(200)]
    addrs += [base + rng.randrange(0, 300) for _ in range(300)]
    addrs += [io + rng.randrange(-8, 16) & M for _ in range(100)]
    out = []
    n = 0
    for a in addrs:
        for size in (1, 2, 4):
            for is_store in (0, 1):
                bad = (size == 2 and a & 1) or (size == 4 and a & 3)
                in_dmem = base <= a < base + 4 * words
                in_io = io <= a < io + 8
                io_ok = in_io and is_store and size == 4
                out += [a, {1: 0, 2: 1, 4: 2}[size], is_store, int(in_dmem), int(io_ok and not bad), int(bool(bad)),
                        int(not bad and not (in_dmem or io_ok))]
                n += 1
    return write("map_vectors.hex", out, capacity=7*5000), n


def main():
    os.makedirs(OUT, exist_ok=True)
    rng = random.Random(20261212)
    print("alu vectors     :", gen_alu(rng)[1])
    print("muldiv vectors  :", gen_muldiv(rng)[1])
    n, acc = gen_decoder()
    print(f"decoder table   : {n} entries, {acc} (opcode,funct3,funct7) combinations accepted")
    print("immgen vectors  :", gen_immgen(rng)[1])
    print("memory ops      :", gen_mem(rng)[1])
    print("decoder random  :", gen_decoder_random(rng)[1])
    print("control table   :", gen_control()[1], "insn codes")
    print("memory-map ops  :", gen_map(rng)[1])


if __name__ == "__main__":
    main()
