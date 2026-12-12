# TinyGPT-RV

**A tiny GPT, trained from scratch, running on a RISC-V CPU that was also built from scratch - in simulation.**

A 14,528-parameter character-level transformer learns to invent first names. Its inference code is
plain C with integer arithmetic only. That C is compiled for a **single-cycle 32-bit RISC-V CPU written
in SystemVerilog** (`rtl/`) and run on it in an RTL simulation. The CPU's output is compared, character
by character and hash by hash, with the *same C code* compiled for the host. They match bit for bit.

> **Scope - please read.** The CPU, **TinyRV32X**, implements **45 instructions: RV32I without
> `FENCE` / `ECALL` / `EBREAK` / CSRs, plus the M extension.** It is **not** a complete or compliant
> RV32I core, and no RISC-V compliance suite has been run against it. Everything is verified **in
> simulation only**: nothing has been synthesised or put on an FPGA, and the multiplier / divider are
> combinational, which is not realistic for hardware. The GitHub Actions workflow has been written but
> **never run on GitHub**. See [Verification](#verification-summary) and
> [docs/verification.md](docs/verification.md#7-what-is-not-verified).

```
$ make gpt-full          # the GPT generating 8 names on the RTL, checked against the host build
ixtys e68d8cbb           <- name, and a hash of every logit that produced it
jayan 6a9208b4
lucen 24240502
meanan e8c659ac
paran bc84faf9
auria 1bf0c65b
gracy a4ec75a0
bahdi de4b3e0e
DONE fba6fe7e
RESULT: PASS - 140 checks, 0 failures; exit code 0 after 8,565,304 cycles
```

The names are the model's own output (sampled with a fixed seed). The expected text was produced
by the host build of the same C code; the testbench compares every character as the CPU prints it.

## What is in here

```
  names.txt --train--> float weights --quantise--> int16 weights.h
  (model/train.py)     (NumPy GPT,                 (model/export.py)
                        hand-written backprop)            |
                                                          v
        sw/gpt.c  (integer-only inference)  --gcc host-->  reference output
                  |                                              |
                  +--riscv64-unknown-elf-gcc rv32im--> program   | must be identical
                                 |                               |
                                 v                               v
        rtl/  TinyRV32X CPU, simulated in Icarus Verilog --> tb/tb_gpt.sv compares
```

| Part | Where | What |
|---|---|---|
| Model + training | `model/` | NumPy GPT with hand-written backprop (gradient-checked), Adam training, int16 quantisation |
| Integer inference | `sw/` | the same C file runs on the host and on the CPU: matrix products in int64, integer RMSNorm and softmax, no floating point |
| CPU | `rtl/` | single-cycle RISC-V (45 instructions), 12 SystemVerilog modules + 1 package |
| Verification | `tb/`, `scripts/`, `programs/` | 12 self-checking testbenches, an independent Python simulator, 32 hand-derived programs, 300 random programs, 157 injected bugs |
| Docs | `docs/`, `PROJECT_REPORT.md` | architecture, ISA, numerics, verification, publishing |

## Results

| | |
|---|---|
| Model | 1 layer, 4 heads, width 32, context 16, **14,528 parameters**; validation loss **2.047 nats/char** (uniform guessing: 3.30) |
| Integer vs float model (600 validation names, 4,250 predictions) | max logit error 0.0044; top-1 agreement 99.98 %; cross-entropy 2.0587 vs 2.0587 |
| Program size | 3.4 KB of code, 29 KB of weights and tables, 4 KB of KV cache |
| Cost of 8 names | **8,565,304 instructions = 8,565,304 clock cycles** (CPI = 1, about 1.07 M cycles per name) |
| Simulation speed | about 27,000 cycles/s in Icarus Verilog, so about 5.5 minutes for 8 names |
| CPU output vs host output | identical (every character and every hash) |

The model is tiny and its names are mediocre (`ixtys`, `jayan`, `lucen`, `meanan`): the point is the
whole stack, not the quality of the model. At a hypothetical 100 MHz an 8-name run would take
about 0.09 s - but that is arithmetic on the cycle count, not a measurement, because the design has not
been synthesised and has no timing figure.

## Quick start

Needs `iverilog` (12.x), `make`, `python3` with `numpy`, a host `gcc`, and the RISC-V bare-metal GCC.

```bash
# Debian / Ubuntu
sudo apt-get install iverilog make python3 python3-numpy gcc gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf
# optional: verilator (for make lint)

make test        # all checks and testbenches, about 2 minutes (the GPT run uses 2 names)
make gpt-full    # the 8-name GPT run on the RTL, about 6 minutes
make lint        # Verilator -Wall lint of the RTL
make mutation    # inject 157 bugs into the RTL, confirm the tests catch them (about 30 minutes)
make clean
```

Run everything from the repository root. The trained weights are committed (`model/weights_float.npz`,
`sw/weights.h`), so nothing needs training to test. To retrain and re-export (about two minutes):

```bash
cd model && python3 train.py && python3 export.py
```

Retraining reproduces the same numbers only on the same NumPy / platform; floating-point details can differ.

## Verification summary

`make test` after `make clean`:

```
TESTBENCH                      CHECKS  RESULT
---------                      ------  ------
tb_alu                          56533  PASS
tb_muldiv                       34641  PASS
tb_register_file                11262  PASS
tb_decoder                     510842  PASS
tb_control_unit                    83  PASS
tb_immediate_generator          15004  PASS
tb_memory                        9865  PASS
tb_instruction_memory              31  PASS
tb_reset                           63  PASS
tb_directed                      9537  PASS
tb_rand                         89400  PASS
tb_gpt                             49  PASS

ALL 12 TESTBENCHES PASSED (737310 checks)
```

* **Unit testbenches** for every module: vectors computed by an independent Python model; the decoder is swept over **all 131,072 encodings** of (opcode, funct3, funct7).
* **ISA table cross-checked against the GNU assembler/objdump**: 270 instructions agree, all 45 mnemonics covered, 21 words correctly rejected.
* **32 directed programs with hand-derived expected state** and **300 random programs checked against a separate Python simulator**; the complete architectural state is compared. Together they execute all 45 instructions and provoke all 4 trap causes.
* **End to end:** the GPT on the RTL prints exactly what the host build prints (2 names in `make test`, 8 names in `make gpt-full`).
* **The tests were tested:** 157 injected RTL bugs, **148 killed**, 9 argued equivalent, **0 unexplained survivors** - after finding and fixing 5 gaps in the author's own tests ([details](docs/verification.md#6-mutation-testing)).
* Verilator `-Wall` lint and `iverilog -Wall`: no warnings. The host reference passes UBSan + ASan.

Everything above ran in this repository's development environment. **Not done**: compliance suite, synthesis,
formal verification, any simulator but Icarus Verilog 12.0, a GitHub Actions run. Details and caveats:
[docs/verification.md](docs/verification.md).

## Repository layout

```
TinyGPT-RV/
|-- rtl/          SystemVerilog CPU (12 modules + a package)
|-- tb/           testbenches (+ tb_util.svh, tb_diff.svh) and generated vectors in tb/data/ (not committed)
|-- sw/           the GPT inference code (gpt.c), demo, startup code, linker script, weights.h
|-- model/        NumPy GPT, training, quantisation, gradient check, int-vs-float comparison, names dataset
|-- programs/     directed test programs with hand-derived expected state
|-- scripts/      ISA table, Python simulator, vector / program generators, run_tests.sh, mutation_test.py, coverage.py
|-- docs/         architecture, isa-support, gpt-model, verification, publishing
|-- .github/workflows/ci.yml
|-- Makefile  README.md  PROJECT_REPORT.md  LICENSE  .gitignore
```

## Documentation

* [docs/architecture.md](docs/architecture.md) - CPU modules, datapath, traps, reset, I/O
* [docs/isa-support.md](docs/isa-support.md) - the 45 instructions, what is missing, memory map
* [docs/gpt-model.md](docs/gpt-model.md) - the model, quantisation, integer arithmetic, how well it matches
* [docs/verification.md](docs/verification.md) - what was checked, against what, and what was not
* [docs/publishing.md](docs/publishing.md) - putting it on GitHub
* [PROJECT_REPORT.md](PROJECT_REPORT.md) - design decisions, problems found, honest assessment

## Limitations

* **Not RV32I-complete, not compliance-tested** (no `FENCE`, `ECALL`, `EBREAK`, CSRs; no C, A, F, D).
* **Simulation only.** Not synthesised; no timing, area or power figures. The 64-bit multiply and the
  32-bit divide are single-cycle behavioural models.
* **Harvard memory map specific to this project** (code at 0, 64 KiB RAM at `0x1000_0000`, a tiny output
  port at `0x2000_0000`), not a standard platform. Traps halt the CPU; there are no exception handlers.
* **Slow to simulate** (about 27 k cycles/s), which is why the model has only 14.5 k parameters.
* **The model is a toy**: quality was measured on 600 validation names; sampled names are judged by eye.
* **One simulator** (Icarus 12.0); the RTL avoids constructs it does not support.

## Credits and license

* The task and data follow Andrej Karpathy's **makemore** (the names dataset, `model/data/names.txt`, MIT
  license) and his minimal GPT / `llama2.c` work. This repository contains no code or weights from them;
  the model, trainer, quantiser, inference code, CPU and tests were written for this project.
* TinyRV32X grows out of the author's earlier **TinyRV32** (a 16-instruction subset, separate repository).
* MIT license, see [LICENSE](LICENSE). Replace "TinyGPT-RV contributors" with your name if you like.
