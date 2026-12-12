#!/usr/bin/env python3
"""Instruction and trap coverage of the test programs, measured on the ISS.

Reports, for each program set (directed, random, GPT demo), which of the 45 instructions were
executed at least once, how often, and which trap causes occurred.  This measures what the
PROGRAMS exercise; it is not code coverage of the RTL.

    python3 scripts/coverage.py [--gpt build/gpt_quick] [--directed build/directed] [--rand build/rand]

Exit status is non-zero if the union of all sets misses an instruction or a trap cause.
"""

import argparse
import collections
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isa            # noqa: E402
import rv_iss         # noqa: E402

CAUSES = {0: "none (exit)", 1: "illegal instruction", 2: "fetch misaligned", 3: "data misaligned", 4: "data access fault"}


def run_program(hex_path, dmem_path=None, max_steps=20_000_000):
    iss = rv_iss.ISS(rv_iss.load_hex(hex_path, 4096),
                     dmem_init=rv_iss.load_hex(dmem_path, 16384) if dmem_path else None)
    counts = collections.Counter()
    while iss.steps < max_steps and not (iss.cause or iss.exited):
        pc = iss.pc
        w = iss.imem[pc >> 2] if pc < 4 * iss.imem_words else 0
        name = isa.decode(w)
        if not iss.step():
            break
        if name:
            counts[name] += 1
    return counts, iss.cause


def run_set(label, items):
    counts = collections.Counter()
    causes = collections.Counter()
    for hex_path, dmem_path in items:
        c, cause = run_program(hex_path, dmem_path)
        counts.update(c)
        causes[cause] += 1
    return label, counts, causes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--directed", default="build/directed")
    ap.add_argument("--rand", default="build/rand")
    ap.add_argument("--gpt", default="build/gpt_quick")
    a = ap.parse_args()

    sets = []
    with open(os.path.join(a.directed, "list.txt")) as f:
        names = [l.strip() for l in f if l.strip()]
    sets.append(run_set("directed", [(os.path.join(a.directed, "p%d.hex" % i), None) for i in range(len(names))]))
    nrand = len([f for f in os.listdir(a.rand) if f.endswith(".hex")])
    sets.append(run_set("random", [(os.path.join(a.rand, "p%d.hex" % i), None) for i in range(nrand)]))
    sets.append(run_set("GPT demo", [(os.path.join(a.gpt, "gpt.imem.hex"), os.path.join(a.gpt, "gpt.dmem.hex"))]))

    universe = list(isa.NAMES)
    total = collections.Counter()
    total_causes = collections.Counter()
    for _, c, k in sets:
        total.update(c)
        total_causes.update(k)

    print("%-10s %-22s" % ("insn", "executed (directed / random / GPT)"))
    for n in universe:
        row = [s[1].get(n, 0) for s in sets]
        print("%-10s %9d %9d %9d%s" % (n, row[0], row[1], row[2], "   <-- never" if not any(row) else ""))
    print()
    for label, c, k in sets:
        missing = [n for n in universe if not c.get(n)]
        print("%-9s: %2d of %d instructions executed, %d never: %s" % (label, len(universe) - len(missing), len(universe),
                                                                  len(missing), " ".join(missing) or "-"))
        print("           programs ended by: " + ", ".join("%s x%d" % (CAUSES.get(cz, cz), n) for cz, n in sorted(k.items())))
    missing = [n for n in universe if not total.get(n)]
    missing_causes = [CAUSES[c] for c in CAUSES if c not in total_causes]
    print("\nunion    : %d of %d instructions executed, trap causes missing: %s" %
          (len(universe) - len(missing), len(universe), ", ".join(missing_causes) or "none"))
    return 1 if missing or missing_causes else 0


if __name__ == "__main__":
    sys.exit(main())
