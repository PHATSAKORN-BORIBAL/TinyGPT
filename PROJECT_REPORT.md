# TinyGPT-RV - project report

## 1. Summary

TinyGPT-RV runs a small GPT language model on a RISC-V CPU, both built from scratch, entirely in
simulation. A 14,528-parameter character-level transformer is trained on a names dataset (NumPy, hand-written
backpropagation), quantised to int16 weights with Q14 activations, and run by integer-only C code that is
compiled twice: for the host (the reference) and for the CPU, **TinyRV32X** - a single-cycle SystemVerilog
core with 45 instructions (RV32I without `FENCE` / `ECALL` / `EBREAK` / CSRs, plus M) that grew out of the
earlier 16-instruction TinyRV32.

The headline result: the 8-name GPT run on the RTL took 8,565,304 cycles in Icarus Verilog (CPI = 1) and its
output - every name and every logit hash - is identical to the host build's.
The test suite (12 self-checking testbenches, 737,310 checks) passes, and it was itself tested by injecting 157 bugs
into the RTL (148 detected, 9 that cannot change behaviour, none unexplained); that process found and led to fixing five gaps in the tests.

This is **not** a full RV32I implementation, it was **not** compliance-tested, **not** synthesised and the GitHub
Actions workflow has **never been run on GitHub**. Section 8 lists the limits.

## 2. What was delivered

| Deliverable | Status |
|---|---|
| TinyRV32X RTL, 12 modules + a package | done; compiles with `iverilog -g2012 -Wall` and Verilator `--lint-only -Wall` without warnings |
| Model: NumPy GPT, trainer, gradient check, quantiser, comparison | done; gradient check max relative error 2.1e-6; validation loss 2.047 |
| Integer inference in C, host + RISC-V builds | done; identical output, UBSan/ASan clean |
| Testbenches: 12 (unit, program-level, end-to-end) | done; 737,310 checks, 0 failures |
| Python ISS, ISA table (checked against GNU as/objdump), vector and program generators | done |
| Mutation testing (157 mutants) | done; see section 6 |
| Makefile, GitHub Actions workflow | Makefile run locally; **workflow not run on GitHub** |
| README, docs/, this report, MIT license | done |

## 3. CPU design decisions

* **Why 45 instructions.** The goal was to run code produced by an ordinary C compiler. `rv32im` GCC output
  needs shifts, byte/halfword access, `jalr` (returns, function pointers), `lui`/`auipc`, all branches,
  and `mul`/`mulh`/`divu`/`remu` for the 64-bit arithmetic. The compiled GPT uses 32 of the 45 instructions;
  the rest are implemented because a general C program would need them. Instructions that the program never
  needs and that need CSR machinery (`ecall`, `ebreak`, `csr*`, `fence`) were left out, and the core says
  so instead of silently ignoring them: they trap as illegal.
* **Single cycle, Harvard.** The simplest correct structure; CPI = 1 is then a measured fact. The cost is a
  long combinational path (never measured, since there is no synthesis).
* **Traps halt the CPU** (no CSRs). Every fault has defined behaviour: no architectural effect, sticky `halted`,
  a `trap_cause`, PC stays on the faulting instruction. This keeps the model small enough to check exhaustively.
* **Combinational M extension.** One shared 32x32->64 multiplier and one unsigned divider. Unrealistic for
  hardware timing but simple and verifiable; an `en` input keeps unused operators idle in simulation.
* **Strict decoder.** Reserved encodings are rejected, not ignored: the decoder accepts exactly 5,781 of
  the 2^17 (opcode, funct3, funct7) combinations, all swept by `tb_decoder`.
* **Memory map.** Code at 0 (16 KiB, fetch only), data at `0x1000_0000` (64 KiB), an 8-byte output block at
  `0x2000_0000` (PUTCHAR, EXIT) for the testbench. Constants live in the data RAM because the instruction
  memory cannot be read as data.

## 4. Model and numerics decisions

* Small enough for simulation: 8 names ~ 8.6 M instructions at ~27 k cycles/s. 1 layer, width 32, 4 heads,
  context 16, 14,528 parameters.
* **RMSNorm without gain, no biases, ReLU, untied head**: fewer tensors and no per-channel scales to fold in.
* **int16 weights with per-tensor power-of-two scale; Q14 int32 activations; int64 accumulators.** Overflow
  analysis: a 128-term dot product of a Q14 activation (|x| well below 2^31) and an int16 weight fits easily
  in 64 bits; `mul` + `mulh` produce it on a 32-bit core.
* **Softmax**: base-2 table with 65 entries and linear interpolation; no `exp`, no floating point.
* **Fingerprint**: an FNV-1a hash of every logit of every step is printed with each name, so a difference
  in any logit (not just in the sampled letter) is visible in the comparison.
* **One C source for both targets.** The reference is the same code, so a discrepancy can only come
  from the CPU, the compiler's RISC-V back end or undefined behaviour. UBSan/ASan found none.

## 5. Verification approach

Independent oracles, strict pass criteria, tests of the tests. Details: [docs/verification.md](docs/verification.md).

| Testbench | Tests | What it checks | Expected values from | Checks |
|---|---|---|---|---:|
| `tb_alu` | ALU | 28,260 vectors: all 10 operations, zero flag, edge operands; undefined op codes give 0 | Python | 56,533 |
| `tb_muldiv` | multiplier / divider | 34,608 vectors: all 8 M operations, divide by zero, `INT_MIN / -1`, all sign combinations; `en = 0` gives 0 | Python | 34,641 |
| `tb_register_file` | register file | `x0`, both read ports, write enable, reset, random access (module unchanged from TinyRV32) | model in the TB | 11,262 |
| `tb_decoder` | decoder | exhaustive sweep of all 131,072 (opcode, funct3, funct7) combinations + 124,348 words + field extraction | `isa.py` table (checked against GNU as) | 510,842 |
| `tb_control_unit` | control unit | control signals of every insn code 0..63 (with care masks); codes 46..63 and ILLEGAL have no side effects | Python table | 83 |
| `tb_immediate_generator` | immediates | 15,000 I/S/B/J/U vectors built by the Python encoders, including the extremes; undefined selects give 0 | `isa.py` encoders | 15,004 |
| `tb_memory` | memory map + RAM | 3,798 address / size / load-store cases around every region boundary; 6,000 aligned byte / halfword / word loads and stores with sign / zero extension; write-enable check | Python | 9,865 |
| `tb_instruction_memory` | instruction memory | zero-initialised, read-back, fetches past the end return 0 and never alias | model in the TB | 31 |
| `tb_reset` | reset behaviour | reset clears halt / cause / pc / registers but not the memories; no store and no I/O strobe in a reset cycle; a trap is not latched in a reset cycle | hand-derived | 63 |
| `tb_directed` | directed programs | 32 programs (7 end by EXIT, 25 by a trap), complete final state compared (registers, pc, cause, I/O, 256 RAM words) | **hand-derived** expected state | 9,537 |
| `tb_rand` | random programs | 300 random programs (195 EXIT, 105 trap, all 4 trap causes), complete final state compared | Python ISS | 89,400 |
| `tb_gpt` | GPT end to end | 2 names generated on the RTL; every printed character compared with the host build's output | host-compiled C | 49 |
| | | **total, 12 testbenches** | | **737,310** |

## 6. Mutation testing and what it found

Result of the final run (after all the fixes below), 157 mutants:

| | |
|---|---:|
| mutants | 157 |
| **killed** (some testbench failed) | **148** |
| survived, argued equivalent (below) | 9 |
| survived, unexpected | **0** |
| did not compile | 0 |

First failing testbench per killed mutant: tb_alu 12; tb_control_unit 27; tb_decoder 20; tb_directed 18; tb_immediate_generator 9; tb_instruction_memory 2; tb_memory 22; tb_muldiv 20; tb_register_file 6; tb_reset 12.

The 9 survivors were also run against the GPT program (`tb_gpt`), which did not kill any of them; and `tb_gpt` was not the first to fail for any of the 148 killed mutants. The unit and program-level tests are what catches bugs; the GPT run is the end-to-end confirmation.

Mutants that survive, and why I believe they cannot change behaviour:

* `md_default_op` - undefined op code: md_op_e covers all 8 values of the 3-bit op, so the default branch cannot be reached
* `top_priority_swapped_misaligned_fault` - misaligned / fault priority swapped (map still exclusive): memory_map already makes misaligned and access_fault mutually exclusive (access_fault contains ~bad_align), so their order cannot matter
* `top_priority_illegal_last` - fetch misalignment checked before illegal: an illegal instruction has all control outputs at their defaults (no jump, no branch), so take_target and fetch_misaligned are 0 whenever illegal is 1
* `top_dmem_we_when_halted` - a store while halted still writes memory: a store with sel_dmem & ~dmem_misaligned is a legal store and never traps, while halted the PC stays on the instruction that trapped, so that instruction is never such a store
* `top_commit_ignores_halt` - instructions may commit while halted: while halted the PC is frozen on the instruction that trapped, so cause_now is still not TRAP_NONE and commit stays 0 anyway
* `top_trap_now_ignores_halt` - trap_now not gated by halted: while halted the same instruction keeps trapping with the same cause, so re-writing halted and trap_cause changes nothing
* `top_load_data_not_gated` - load data not gated by the access checks: load_data only reaches a register through WB_MEM with commit, and a committing load has already passed every check
* `top_muldiv_always_enabled` - multiplier enable always on: the enable only gates the operands to keep simulation fast; the result is used only when wb_sel == WB_MD
* `map_sel_dmem_ignores_access` - sel_dmem high without an access: sel_dmem is always combined with mem_write or mem_read downstream, so it makes no difference when there is no access

**Found and fixed:**

1. **`en = 0` check too weak** (`md_enable_ignored`): `tb_muldiv` tested "result is 0 when the unit is disabled" only with a
   non-zero divisor, so a mutant that ignored `en` passed (with a zero divisor it would return all ones). The test now
   uses zero and non-zero operands for every operation.
2. **Reset did not check `trap_cause`** (`top_reset_keeps_cause`): the program-level testbench recorded `trap_cause` only
   when the CPU was halted, so a reset that left an old cause behind was invisible. It now checks `halted`, `trap_cause`
   and `pc` after every reset (also after a previous program's trap), and records `trap_cause` even when not halted.
3. **No test for a store / I/O strobe in the reset cycle** (`top_io_valid_in_reset`): the I/O strobe was not checked
   at all while `rst` is high. New testbench `tb_reset`, which stops the CPU exactly on the store and asserts reset.
4. **No test that the instruction memory returns 0 past its end** (`imem_aliases`): no program ever jumped outside the
   16 KiB instruction memory. New unit testbench `tb_instruction_memory` and two directed programs
   (`trap_fetch_past_imem`, `trap_fetch_from_ram_address`).
5. **Instruction memory init value untested** (`imem_not_zero_init`): the testbenches zeroed the memory themselves, so the
   module's own zero initialisation (which makes unwritten words illegal) was never exercised. Covered by `tb_instruction_memory`.

Two mutants that I first labelled "equivalent" (`rf_x0_stored`, `imm_undefined_select`) were in fact killed by the white-box
register-file test and by the immediate-generator test of undefined selects; the script flags such cases, and I
removed the labels. The remaining nine labels all survived every test, including the GPT run.

## 7. Problems met along the way

1. **`torch` was not available** and the PyTorch download host was blocked. Training was rewritten in NumPy with
   hand-written backpropagation, and a finite-difference gradient check (float64) was added so the gradients
   are not taken on faith.
2. **Simulation was far too slow** at first (under 2,000 cycles/s) because the 64-bit multiplier and divider were
   evaluated every cycle. Gating their operands with an enable and sharing one multiplier / divider brought it
   to about 27,000 cycles/s (8 names in 5.5 minutes instead of more than an hour).
3. **Icarus Verilog 12 limitations**: no constant part-selects of signals inside `always_comb`, no string
   arrays in ternaries, untyped `parameter` needed for file names. Worked around in the RTL and testbenches; the
   RTL still passes Verilator lint.
4. **Simulator warnings as failures.** Several vector files were shorter than the arrays the testbenches
   declared and Icarus warned from `$readmemh`; `run_tests.sh` correctly turned those testbenches red. The
   generator now pads each file.
5. **Test gaps found by the author's own mutation testing** - see section 6.
6. **Executable bit lost in the GitHub web uploader** (found in the earlier TinyRV32 project): the Makefile
   runs scripts through `bash`.

## 8. Limitations (honest assessment)

* Not a complete RV32I core; no compliance suite run.
* Simulation only: no synthesis, no timing, area or power; the single-cycle multiply/divide is not
  realistic hardware.
* One simulator (Icarus 12.0); Verilator only for lint.
* The GitHub Actions workflow is untested on GitHub.
* The ISS, RTL and vector generators share an author (common-mode risk, partly mitigated by the GNU
  assembler cross-check, hand-derived expected states and GCC-compiled code working).
* The model is a toy; its quality was measured on 600 names and by eye.
* Random test programs have no backward branches.
* 157 mutants sample the space of possible bugs; "equivalent" verdicts are arguments, not proofs.

## 9. Possible next steps

1. Run the RISC-V architecture tests (needs `ecall`/CSR support or an adapted harness).
2. Synthesise (needs `sv2v` or a newer front end), replace the divider by a multi-cycle unit, report area and timing.
3. A pipelined version with forwarding, reusing the same test infrastructure (ISS comparison, mutation tests).
4. A larger model (more layers, bigger width) now that the multiply-accumulate loop dominates the cycle count.
5. Formal verification of the decoder and datapath (e.g. `riscv-formal`).

## 10. Environment

Ubuntu 24.04, Icarus Verilog 12.0, Verilator 5.x (lint only), `riscv64-unknown-elf-gcc` 13.2, host `gcc`,
Python 3 with NumPy. Dataset: makemore `names.txt` (Andrej Karpathy, MIT).
