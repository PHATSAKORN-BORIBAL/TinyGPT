"""Independent description of the 45 implemented instructions.

This table is written from the RISC-V specification, not from the RTL, and is
cross-checked against the GNU assembler/disassembler by `check_isa.py`.  It is
used by the instruction-set simulator, the random-program generator and the
testbench-vector generators.
"""

MASK32 = 0xFFFFFFFF

# name: (funct7, funct3)
R_TYPE = {
    "add": (0x00, 0), "sub": (0x20, 0), "sll": (0x00, 1), "slt": (0x00, 2), "sltu": (0x00, 3),
    "xor": (0x00, 4), "srl": (0x00, 5), "sra": (0x20, 5), "or": (0x00, 6), "and": (0x00, 7),
    "mul": (0x01, 0), "mulh": (0x01, 1), "mulhsu": (0x01, 2), "mulhu": (0x01, 3),
    "div": (0x01, 4), "divu": (0x01, 5), "rem": (0x01, 6), "remu": (0x01, 7),
}
I_ALU = {"addi": 0, "slti": 2, "sltiu": 3, "xori": 4, "ori": 6, "andi": 7}          # name: funct3
SHIFT_I = {"slli": (0x00, 1), "srli": (0x00, 5), "srai": (0x20, 5)}                  # name: (funct7, funct3)
LOADS = {"lb": 0, "lh": 1, "lw": 2, "lbu": 4, "lhu": 5}
STORES = {"sb": 0, "sh": 1, "sw": 2}
BRANCHES = {"beq": 0, "bne": 1, "blt": 4, "bge": 5, "bltu": 6, "bgeu": 7}

OPC = {"load": 0x03, "op_imm": 0x13, "auipc": 0x17, "store": 0x23, "op": 0x33, "lui": 0x37,
       "branch": 0x63, "jalr": 0x67, "jal": 0x6F}


def _build():
    t = {}                                   # name -> (match, mask)
    for n, (f7, f3) in R_TYPE.items():
        t[n] = ((f7 << 25) | (f3 << 12) | OPC["op"], 0xFE00707F)
    for n, f3 in I_ALU.items():
        t[n] = ((f3 << 12) | OPC["op_imm"], 0x0000707F)
    for n, (f7, f3) in SHIFT_I.items():
        t[n] = ((f7 << 25) | (f3 << 12) | OPC["op_imm"], 0xFE00707F)
    for n, f3 in LOADS.items():
        t[n] = ((f3 << 12) | OPC["load"], 0x0000707F)
    for n, f3 in STORES.items():
        t[n] = ((f3 << 12) | OPC["store"], 0x0000707F)
    for n, f3 in BRANCHES.items():
        t[n] = ((f3 << 12) | OPC["branch"], 0x0000707F)
    t["lui"] = (OPC["lui"], 0x7F)
    t["auipc"] = (OPC["auipc"], 0x7F)
    t["jal"] = (OPC["jal"], 0x7F)
    t["jalr"] = ((0 << 12) | OPC["jalr"], 0x0000707F)
    return t


TABLE = _build()
NAMES = list(TABLE)                           # 45 instructions
assert len(NAMES) == 45


def decode(word):
    """Return the mnemonic of `word`, or None if it is not one of the 45 instructions."""
    word &= MASK32
    hits = [n for n, (m, k) in TABLE.items() if (word & k) == m]
    assert len(hits) <= 1, (hex(word), hits)       # encodings must not overlap
    return hits[0] if hits else None


# ---------------------------------------------------------------- encoders
def _chk_reg(*regs):
    for r in regs:
        assert 0 <= r < 32


def enc_r(name, rd, rs1, rs2):
    _chk_reg(rd, rs1, rs2)
    m, _ = TABLE[name]
    return m | (rd << 7) | (rs1 << 15) | (rs2 << 20)


def enc_i(name, rd, rs1, imm):
    """OP-IMM (non-shift), loads, jalr: imm in [-2048, 2047]."""
    _chk_reg(rd, rs1)
    assert -2048 <= imm <= 2047
    m, _ = TABLE[name]
    return m | (rd << 7) | (rs1 << 15) | ((imm & 0xFFF) << 20)


def enc_shift(name, rd, rs1, shamt):
    _chk_reg(rd, rs1)
    assert 0 <= shamt < 32
    m, _ = TABLE[name]
    return m | (rd << 7) | (rs1 << 15) | (shamt << 20)


def enc_s(name, rs1, rs2, imm):
    _chk_reg(rs1, rs2)
    assert -2048 <= imm <= 2047
    m, _ = TABLE[name]
    imm &= 0xFFF
    return m | ((imm & 0x1F) << 7) | (rs1 << 15) | (rs2 << 20) | ((imm >> 5) << 25)


def enc_b(name, rs1, rs2, imm):
    _chk_reg(rs1, rs2)
    assert -4096 <= imm <= 4094 and imm % 2 == 0
    m, _ = TABLE[name]
    i = imm & 0x1FFF
    return (m | (((i >> 12) & 1) << 31) | (((i >> 5) & 0x3F) << 25) | (rs1 << 15) | (rs2 << 20)
            | (((i >> 1) & 0xF) << 8) | (((i >> 11) & 1) << 7))


def enc_u(name, rd, imm20):
    _chk_reg(rd)
    assert 0 <= imm20 < (1 << 20)
    m, _ = TABLE[name]
    return m | (rd << 7) | (imm20 << 12)


def enc_j(rd, imm):
    _chk_reg(rd)
    assert -(1 << 20) <= imm < (1 << 20) and imm % 2 == 0
    m, _ = TABLE["jal"]
    i = imm & 0x1FFFFF
    return (m | (rd << 7) | (((i >> 20) & 1) << 31) | (((i >> 1) & 0x3FF) << 21)
            | (((i >> 11) & 1) << 20) | (((i >> 12) & 0xFF) << 12))


# ---------------------------------------------------------------- field extraction (for the ISS)
def sext(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def imm_i(w):
    return sext(w >> 20, 12)


def imm_s(w):
    return sext(((w >> 25) << 5) | ((w >> 7) & 0x1F), 12)


def imm_b(w):
    return sext((((w >> 31) & 1) << 12) | (((w >> 7) & 1) << 11) | (((w >> 25) & 0x3F) << 5) | (((w >> 8) & 0xF) << 1), 13)


def imm_u(w):
    return sext(w & 0xFFFFF000, 32)


def imm_j(w):
    return sext((((w >> 31) & 1) << 20) | (((w >> 12) & 0xFF) << 12) | (((w >> 20) & 1) << 11) | (((w >> 21) & 0x3FF) << 1), 21)
