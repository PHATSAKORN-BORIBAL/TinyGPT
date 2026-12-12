#!/usr/bin/env python3
"""Directed tests with hand-derived expected results.

Every programs/directed/NAME.S carries its expected final state in `# EXPECT` comment
lines, worked out by hand from the specification (not copied from any simulator):

    # EXPECT x5 = 0xFFFFFFFF          a register (all registers not listed must be 0)
    # EXPECT mem[0x4] = 0xAAEFBEEF    a data-RAM word, byte offset from the RAM base
    # EXPECT io_count = 1             number of I/O stores
    # EXPECT io_sum = 0               32-bit sum of the stored values
    # EXPECT cause = 3                trap cause (1 illegal, 2 fetch misaligned, 3 data misaligned, 4 access fault)
    # EXPECT pc = 0x4000              final pc, only for programs that end somewhere other than at `fault` / after `done`
    # EXPECT exit | trap              how the program ends

The final pc is normally not written by hand: the label `done` (EXIT store; pc ends one
instruction later) or `fault` (the trapping instruction) in the source gives it. A program whose
trapping instruction is not in its own code (a jump out of the instruction memory) states the pc
explicitly with `# EXPECT pc = ...`.

    directed.py iss           run all programs on the instruction-set simulator and compare
    directed.py gen OUTDIR    assemble all programs into OUTDIR/pK.hex + pK.exp + list.txt
                              (tb/tb_rand.sv runs them on the RTL: +dir=OUTDIR +list=OUTDIR/list.txt)
"""
import glob
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rv_iss

SRC_DIR = os.path.join(HERE, "..", "programs", "directed")
AS, OBJCOPY, NM = "riscv64-unknown-elf-as", "riscv64-unknown-elf-objcopy", "riscv64-unknown-elf-nm"
M = 0xFFFFFFFF


def parse_expect(path):
    regs, mem, extra, flags = {}, {}, {}, set()
    for line in open(path):
        m = re.match(r"#\s*EXPECT\s+(.*)$", line.strip())
        if not m:
            continue
        item = m.group(1).strip()
        if item in ("exit", "trap"):
            flags.add(item)
        elif (r := re.match(r"x(\d+)\s*=\s*(\S+)$", item)):
            regs[int(r.group(1))] = int(r.group(2), 0) & M
        elif (r := re.match(r"mem\[(\S+)\]\s*=\s*(\S+)$", item)):
            off = int(r.group(1), 0)
            assert off % 4 == 0 and 0 <= off < 1024, f"{path}: bad mem offset {off}"
            mem[off // 4] = int(r.group(2), 0) & M
        elif (r := re.match(r"(io_count|io_sum|cause|pc)\s*=\s*(\S+)$", item)):
            extra[r.group(1)] = int(r.group(2), 0) & M
        else:
            raise ValueError(f"{path}: cannot parse EXPECT line: {item}")
    assert flags in ({"exit"}, {"trap"}), f"{path}: need exactly one of 'exit' / 'trap'"
    return regs, mem, extra, flags


def assemble(src):
    """Return (list of words, symbol table) for an assembly file."""
    with tempfile.TemporaryDirectory() as d:
        obj, binf = os.path.join(d, "a.o"), os.path.join(d, "a.bin")
        subprocess.run([AS, "-march=rv32im", "-mabi=ilp32", "-mno-relax", src, "-o", obj], check=True)
        subprocess.run([OBJCOPY, "-O", "binary", "-j", ".text", obj, binf], check=True)
        data = open(binf, "rb").read()
        syms = {}
        for ln in subprocess.run([NM, obj], check=True, capture_output=True, text=True).stdout.splitlines():
            p = ln.split()
            if len(p) == 3:
                syms[p[2]] = int(p[0], 16)
    return [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data), 4)], syms


def expected_state(src):
    """The hand-derived final state as the 293-word vector used by tb_rand."""
    regs, mem, extra, flags = parse_expect(src)
    words, syms = assemble(src)
    exits = "exit" in flags
    label = "done" if exits else "fault"
    if "pc" in extra:
        pc = extra["pc"]
    else:
        assert label in syms, f"{src}: no `{label}:` label"
        pc = syms[label] + (4 if exits else 0)
    st = [0] * 32
    for r, v in regs.items():
        assert 1 <= r < 32
        st[r] = v
    dm = [0] * 256
    for i, v in mem.items():
        dm[i] = v
    return words, st + [pc, extra.get("cause", 0), int(exits), extra.get("io_count", 0), extra.get("io_sum", 0)] + dm


def write_hex(path, words, depth=4096):
    with open(path, "w") as f:
        for w in words:
            f.write(f"{w:08x}\n")
        f.write(f"@{depth - 1:08X} 00000000\n")


def programs():
    return sorted(glob.glob(os.path.join(SRC_DIR, "*.S")))


def cmd_iss():
    bad = 0
    for src in programs():
        words, want = expected_state(src)
        iss = rv_iss.ISS(words).run(10000)
        got = iss.state_words()
        diffs = [(i, g, w) for i, (g, w) in enumerate(zip(got, want)) if g != w]
        name = os.path.basename(src)
        if diffs:
            bad += 1
            for i, g, w in diffs[:6]:
                print(f"MISMATCH {name}: state word {i}: ISS 0x{g:08x}, hand-derived 0x{w:08x}")
    if bad:
        sys.exit(f"directed.py iss: {bad} program(s) disagree with the hand-derived expectations")
    print(f"directed.py iss OK: {len(programs())} directed programs match their hand-derived final state on the ISS")


def cmd_gen(outdir):
    os.makedirs(outdir, exist_ok=True)
    names = []
    for k, src in enumerate(programs()):
        words, state = expected_state(src)
        write_hex(os.path.join(outdir, f"p{k}.hex"), words)
        with open(os.path.join(outdir, f"p{k}.exp"), "w") as f:
            f.writelines(f"{v:08x}\n" for v in state)
        names.append(os.path.basename(src)[:-2])
    open(os.path.join(outdir, "list.txt"), "w").write("\n".join(names) + "\n")
    print(f"directed.py gen: {len(names)} programs written to {outdir}")


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "iss":
        cmd_iss()
    elif len(sys.argv) == 3 and sys.argv[1] == "gen":
        cmd_gen(sys.argv[2])
    else:
        sys.exit(__doc__)
