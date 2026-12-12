#!/usr/bin/env python3
"""Cross-check scripts/isa.py against the GNU assembler and disassembler.

For every instruction: assemble a random operand set with riscv64-unknown-elf-as and
check that (a) isa.decode() recognises the word as that instruction, (b) our encoder
produces the identical word, (c) objdump disassembles it back to the same mnemonic.
Also checks that the words the table must reject (FENCE, ECALL, EBREAK, CSR, ...)
are rejected.
"""
import os
import random
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isa

AS = "riscv64-unknown-elf-as"
OBJCOPY = "riscv64-unknown-elf-objcopy"
OBJDUMP = "riscv64-unknown-elf-objdump"


def assemble(lines, march="rv32im"):
    with tempfile.TemporaryDirectory() as d:
        src, obj, binf = (os.path.join(d, n) for n in ("a.s", "a.o", "a.bin"))
        open(src, "w").write("\n".join(lines) + "\n")
        subprocess.run([AS, f"-march={march}", "-mabi=ilp32", "-mno-relax", src, "-o", obj], check=True)
        subprocess.run([OBJCOPY, "-O", "binary", "-j", ".text", obj, binf], check=True)
        data = open(binf, "rb").read()
        dis = subprocess.run([OBJDUMP, "-d", "-M", "no-aliases,numeric", obj], check=True, capture_output=True, text=True).stdout
    words = [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data), 4)]
    mn = []
    for ln in dis.splitlines():
        parts = ln.split("\t")
        if len(parts) >= 3 and parts[0].strip().endswith(":"):
            mn.append(parts[2].split()[0])
    return words, mn


def main():
    rng = random.Random(2024)
    cases = []                                  # (asm text, expected word, expected mnemonic)
    for rep in range(6):
        for n in isa.R_TYPE:
            rd, a, b = rng.randrange(32), rng.randrange(32), rng.randrange(32)
            cases.append((f"{n} x{rd}, x{a}, x{b}", isa.enc_r(n, rd, a, b), n))
        for n in isa.I_ALU:
            rd, a, im = rng.randrange(32), rng.randrange(32), rng.randrange(-2048, 2048)
            cases.append((f"{n} x{rd}, x{a}, {im}", isa.enc_i(n, rd, a, im), n))
        for n in isa.SHIFT_I:
            rd, a, sh = rng.randrange(32), rng.randrange(32), rng.randrange(32)
            cases.append((f"{n} x{rd}, x{a}, {sh}", isa.enc_shift(n, rd, a, sh), n))
        for n in isa.LOADS:
            rd, a, im = rng.randrange(32), rng.randrange(32), rng.randrange(-2048, 2048)
            cases.append((f"{n} x{rd}, {im}(x{a})", isa.enc_i(n, rd, a, im), n))
        for n in isa.STORES:
            a, b, im = rng.randrange(32), rng.randrange(32), rng.randrange(-2048, 2048)
            cases.append((f"{n} x{b}, {im}(x{a})", isa.enc_s(n, a, b, im), n))
        for n in isa.BRANCHES:
            a, b, im = rng.randrange(32), rng.randrange(32), rng.randrange(-2048, 2048) * 2
            sign = "+" if im >= 0 else "-"
            cases.append((f"{n} x{a}, x{b}, .{sign}{abs(im)}", isa.enc_b(n, a, b, im), n))
        for n in ("lui", "auipc"):
            rd, im = rng.randrange(32), rng.randrange(1 << 20)
            cases.append((f"{n} x{rd}, {im}", isa.enc_u(n, rd, im), n))
        rd, im = rng.randrange(32), rng.randrange(-(1 << 19), 1 << 19) * 2
        sign = "+" if im >= 0 else "-"
        cases.append((f"jal x{rd}, .{sign}{abs(im)}", isa.enc_j(rd, im), "jal"))
        rd, a, im = rng.randrange(32), rng.randrange(32), rng.randrange(-2048, 2048)
        cases.append((f"jalr x{rd}, {im}(x{a})", isa.enc_i("jalr", rd, a, im), "jalr"))

    words, mnems = assemble([c[0] for c in cases])
    assert len(words) == len(cases) == len(mnems), (len(words), len(cases), len(mnems))
    bad = 0
    for (text, want, name), got, mn in zip(cases, words, mnems):
        problems = []
        if got != want:
            problems.append(f"encoder {want:08x} != assembler {got:08x}")
        if isa.decode(got) != name:
            problems.append(f"isa.decode -> {isa.decode(got)}")
        if mn != name:
            problems.append(f"objdump says {mn}")
        if problems:
            bad += 1
            print(f"MISMATCH for '{text}': " + "; ".join(problems))
    covered = {c[2] for c in cases}
    assert covered == set(isa.NAMES), set(isa.NAMES) - covered

    # words that must NOT decode: system / fence / CSR / reserved, from the assembler where possible
    rejects, _ = assemble(["fence", "ecall", "ebreak", "csrrw x1, mstatus, x2", "csrrs x0, mstatus, x0",
                           "csrrwi x1, mstatus, 3", "fence.i", "mret", "wfi"], march="rv32im_zicsr_zifencei")
    for w in rejects + [0x00000000, 0xFFFFFFFF, 0x00000001, 0x0000A001]:
        if isa.decode(w) is not None:
            bad += 1
            print(f"MISMATCH: {w:08x} must be rejected but decodes as {isa.decode(w)}")
    # reserved encodings built by hand: bad funct7 on R-type and shift-immediates, bad funct3 everywhere
    for w in (0x02007033 | (0x7F << 25), isa.enc_r("add", 1, 2, 3) | (0x10 << 25),
              isa.enc_shift("slli", 1, 2, 3) | (1 << 25), isa.enc_shift("srli", 1, 2, 3) | (0x10 << 25),
              isa.enc_i("jalr", 1, 2, 0) | (1 << 12), 0x00003003, 0x00003023, 0x00002063):
        if isa.decode(w) is not None:
            bad += 1
            print(f"MISMATCH: reserved word {w:08x} decodes as {isa.decode(w)}")
    if bad:
        sys.exit(f"check_isa: {bad} problems")
    print(f"check_isa OK: {len(cases)} assembled instructions agree with isa.py "
          f"(all {len(isa.NAMES)} mnemonics covered); {len(rejects) + 4 + 8} words correctly rejected")


if __name__ == "__main__":
    main()
