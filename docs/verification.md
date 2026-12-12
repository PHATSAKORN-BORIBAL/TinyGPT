# Verification

This document says what was checked, against what, and - just as important - what was **not**.
Every number below was produced by running the command next to it in the development
environment (Ubuntu 24.04, Icarus Verilog 12.0, `riscv64-unknown-elf-gcc` 13.2, Python 3). A test is
reported as passing only if it ran and its own checks passed (see section 1).

## 1. Principles

* **Self-checking.** Every testbench counts its checks, prints `RESULT: PASS` only if there were
  checks and none failed, and exits non-zero otherwise (`tb/tb_util.svh`).
* **`scripts/run_tests.sh` is stricter than the testbench.** A testbench counts as passed only if the
  simulator exited 0, printed `RESULT: PASS`, printed no `[FAIL]`, `WARNING`, `ERROR` or `FATAL`, and ran at
  least one check. A simulator warning (for example a `$readmemh` that did not fill its array) turns a
  testbench red; this caught real mistakes during development.
* **Independent oracles.** Expected values never come from the RTL under test (section 2).
* **The tests are tested.** Mutation testing (section 6) injects bugs on purpose and checks that
  the testbenches notice. It found gaps in this project's own tests, which were then closed.
* **No invented results.** Cycle counts, check counts and error figures in this repository were read
  from actual runs. Where something was not done, section 7 says so.

## 2. Oracles: where the expected values come from

| Oracle | What it is | Used by |
|---|---|---|
| `scripts/isa.py` | table of all 45 instructions (match / mask), encoders and immediate extractors, **cross-checked against the GNU assembler and `objdump`** by `scripts/check_isa.py`: 270 assembled instructions agree, all 45 mnemonics covered, 21 invalid or unimplemented words (CSR, `ecall`, `fence`, ...) correctly rejected | all vector generators, the ISS |
| `scripts/rv_iss.py` | instruction-set simulator in Python, written from the specification, independent of the RTL | `tb_rand`, `directed.py iss`, GPT-on-ISS check |
| Hand-derived expectations | the final state of each program in `programs/directed/` is written in the file as `# EXPECT` lines, worked out by hand, not copied from a simulator; `directed.py iss` checks the ISS against them, `tb_directed` the RTL | `tb_directed` |
| Python vector generators | `scripts/gen_vectors.py` computes expected ALU, multiply/divide, decoder, immediate, control-signal, memory-map and RAM results with plain Python integers | the unit testbenches |
| The host C compiler | the same GPT source compiled for the host is the reference output for the CPU run | `tb_gpt` |

A weakness to keep in mind: the RTL, the ISS and the vector generator were all written by the same
author. They are independent *implementations*, but a shared misunderstanding of the specification
could survive all of them. The GNU-assembler cross-check, the hand-derived directed expectations and the
fact that GCC-compiled code runs correctly reduce that risk; they do not remove it.

## 3. The testbenches

`make test` runs all of them. Check counts are from one clean `make test`.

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

Notes:

* `tb_decoder` is exhaustive over the *encoding space* of (opcode, funct3, funct7): all 131,072
  combinations, 5,781 of which are valid, plus 124,348 words of valid encodings, single-bit
  corruptions of them and random words.
* `tb_rand` and `tb_directed` compare the **complete architectural state** after each program: 32
  registers, pc, trap cause, whether it exited, the number and sum of I/O writes, and the first 256 RAM
  words. Random programs (`scripts/gen_random_programs.py`, fixed seed) have forward-only control flow,
  edge-case operands, and about a third end in a deliberate trap.
* The unit testbenches include the "undefined" inputs (ALU op codes 10..15, `imm_sel` 5..7, insn codes
  46..63, `en = 0`) so that unreachable-in-the-CPU behaviour is still pinned down.

## 4. End-to-end: the GPT on the RTL

`tb_gpt` loads the cross-compiled program into the CPU's memories and compares every character it
outputs with the reference output of the same C code on the host, as it arrives. It also checks
the exit code is 0, that no trap occurred, and that the whole expected text was produced.

| Run | Result |
|---|---|
| `make test` (2 names) | `tb_gpt` PASS, 49 checks: 2 names, 2,100,274 cycles, output identical to the host build |
| `make gpt-full` (8 names) | `tb_gpt_full` PASS, 140 checks: 8 names, 8,565,304 cycles, output identical to the host build (about 5.5 minutes of simulation) |

Cross-checks of the same program: the Python ISS runs the same binary and produces byte-identical
output (2,100,274 instructions for the 2-name run); the host build passes UBSan + ASan
(`make sanitize`, without `-fwrapv`).

The GPT program uses only 32 of the 45 instructions (section 5), so this test alone says little about the
other 13; the directed and random tests cover them.

## 5. Instruction coverage

`python3 scripts/coverage.py` counts, on the ISS, which instructions the test programs execute.

```
directed : 45 of 45 instructions executed, 0 never: -
           programs ended by: none (exit) x7, illegal instruction x9, fetch misaligned x3, data misaligned x6, data access fault x7
random   : 45 of 45 instructions executed, 0 never: -
           programs ended by: none (exit) x195, illegal instruction x30, fetch misaligned x14, data misaligned x24, data access fault x37
GPT demo : 32 of 45 instructions executed, 13 never: sll slt and mulhsu div rem slti sltiu xori ori lb lhu sh
           programs ended by: none (exit) x1

union    : 45 of 45 instructions executed, trap causes missing: none
```

The directed programs and the random programs **each** execute all 45 instructions, and the four trap causes all occur. The GPT program executes 32 of them (it never uses `sll`, `slt`, `and`, `mulhsu`, `div`, `rem`, `slti`, `sltiu`, `xori`, `ori`, `lb`, `lhu`, `sh`), so those 13 are checked by the other tests only.

This is coverage of the *programs* (which instructions they reach), not of the RTL (lines, branches,
toggles). No RTL code-coverage tool was run.

## 6. Mutation testing

`python3 scripts/mutation_test.py` copies the repository, injects **one** deliberate bug into the RTL
copy, and runs the testbenches (cheapest first, stopping at the first failure). A mutant that
makes every testbench pass is a gap in the tests, or an *equivalent* mutant that cannot change behaviour.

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

**What mutation testing found in this project** (all fixed; the final run above is after the fixes):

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

How to read it: 157 hand-written mutants are a sample of the bugs one could introduce, not all of them,
and the "equivalent" verdicts are arguments, not formal proofs. A high kill rate shows the tests are
sensitive to these kinds of bugs.

## 7. What is not verified

* **Not full RV32I and not compliance-tested.** `FENCE`, `ECALL`, `EBREAK` and CSRs are absent. The
  official RISC-V compliance / architecture tests were **not** run (they rely on CSRs and `ecall`, which
  this core does not have, so they would need adapting).
* **Not synthesised, no timing, no area, no power.** Only simulation and Verilator lint.
* **Combinational multiplier and divider.** Functionally verified, but a single-cycle 32-bit divider
  is not a realistic hardware design.
* **One simulator.** All simulation is Icarus Verilog 12.0. Verilator was used for lint only; no run on a
  commercial simulator.
* **No formal verification.**
* **GitHub Actions has not been run.** The workflow `.github/workflows/ci.yml` was written and its
  YAML parsed, but it has never executed on GitHub. Everything it runs was run locally with the same
  commands.
* **Model quality** was measured on 600 validation names, teacher-forced, plus 2 / 8 sampled names. The
  samples look like names; that is a judgement, not a metric.
* **Random programs have no backward branches**, so loops are tested only by the GPT program and the
  directed branch tests.
* **Shared-author risk** (section 2).
