# Architecture

TinyRV32X is a single-cycle, 32-bit RISC-V CPU, written in synthesisable-style SystemVerilog and
simulated with Icarus Verilog. It is the TinyRV32 core (a 16-instruction subset, published
separately) extended so that ordinary C code compiled with `-march=rv32im` runs on it.

## Overview

* Single cycle: **one instruction per clock cycle (CPI = 1)**, measured: the GPT demo takes exactly
  as many cycles as the instruction-set simulator counts instructions.
* Harvard: instruction memory (4096 words, byte address 0) and data memory (16384 words at
  `0x1000_0000`), plus a small output-only I/O block at `0x2000_0000`.
* 32 x 32-bit register file, `x0` hard-wired to zero, synchronous active-high reset.
* 45 instructions ([isa-support.md](isa-support.md)).
* No CSRs, no interrupts, no exception vectors.

## Modules (`rtl/`)

| Module | Responsibility |
|---|---|
| `tinyrv32x_pkg` | opcodes, the 45-entry `insn_e`, ALU / M / immediate / write-back / size / trap enums |
| `instruction_memory` | read-only word memory; an out-of-range fetch returns 0 (illegal); optional `$readmemh` image |
| `decoder` | field extraction and strict identification of the instruction; `illegal` flag |
| `control_unit` | one `case` per instruction giving every control signal; safe defaults (no side effects) |
| `immediate_generator` | I / S / B / J / U immediates |
| `register_file` | 32 x 32, two read ports, one write port, `x0` masked |
| `alu` | add, sub, and, or, xor, slt, sltu, sll, srl, sra, `zero` flag |
| `muldiv` | M extension: one shared 32x32 -> 64 multiplier and one unsigned divider; signed division via absolute values |
| `memory_map` | which region an address is in; misalignment and access-fault flags; I/O store detection |
| `data_memory` | byte-lane RAM: sign / zero extension on loads, merge on stores |
| `program_counter` | PC register, `pc + 4`, branch / jump target |
| `writeback` | register write data: ALU, memory, pc+4 or M result |
| `cpu_top` | wires everything together; branch decision; trap detection; halt state |

## Datapath

```
              +-----------+     instr      +---------+   controls   +--------------+
   pc ------->| imem      |--------------->| decoder |------------->| control_unit |
              +-----------+                +---------+              +--------------+
                                                |  rs1 rs2 rd imm            | alu_op, md_op, wb_sel, ...
                                                v                            v
              +---------------+  rs1_data  +-----------------+  result  +-----------+
              | register_file |----------->| alu (a, b mux)  |--------->| memory_map|--> faults
              +---------------+  rs2_data  +-----------------+    |     | data_mem  |--> load data
                     ^   |----------------> muldiv  --> md_result|     +-----------+
                     |                                           v           |
                     +------------------- writeback <------------+-----------+
                                     (alu | mem | pc+4 | md)
```

In one cycle: fetch the word at `pc`; decode it; read `rs1` / `rs2`; the ALU computes the result,
the branch condition or the load/store/`jalr` address; `memory_map` classifies the address;
`data_memory` is read (combinationally) or written (at the clock edge); the selected value is
written to `rd` at the clock edge; the PC takes `pc + 4` or the branch / jump target.

Design choices that matter:

* **Branches use the ALU.** `beq/bne` compute `rs1 - rs2` and test the `zero` flag; `blt/bge` use
  `slt`, `bltu/bgeu` use `sltu` and test result bit 0. `br_invert` negates the condition, so there are
  three comparison circuits (not six).
* **`lui` / `auipc` use the ALU too**: operand A is zero or the PC, operand B the U immediate.
* **The multiplier and divider are combinational and behavioural.** They finish in the same cycle,
  which keeps the CPU single-cycle but is not a realistic timing model: a real 32-bit divider in one
  cycle would force a very low clock. The unit's `en` input is high only while an M instruction
  executes; when low the operators see constant inputs. This matters for **simulation speed only** (it
  was <2 000 cycles/s before, ~27 000 cycles/s after) and does not change the logic.
* **The instruction memory cannot be read as data** (Harvard), so the linker script puts constants in
  the data RAM.

## Traps

There are no CSRs or handlers. If the instruction at `pc` has one of these problems it has **no
architectural effect** (no register write, no memory write, no I/O strobe, no PC update), `halted`
is set permanently and `trap_cause` records why. `pc` keeps pointing at the faulting instruction.
Only reset clears the halt.

| Code | Name | Raised when |
|---|---|---|
| 1 | `ILLEGAL_INSN` | not one of the 45 implemented instructions (including a fetch beyond instruction memory) |
| 2 | `FETCH_MISALIGNED` | a taken branch / `jal` / `jalr` target has bit 1 set |
| 3 | `DATA_MISALIGNED` | halfword / word access with a misaligned address |
| 4 | `DATA_OUT_OF_RANGE` | load/store to an address with no memory, a load from I/O or instruction memory, a store to instruction memory, a non-word store to I/O |

At most one of the four conditions can be active for any instruction, so no priority order is
observable: an illegal instruction has all control outputs at their defaults (no jump, branch or
memory access); jumps and branches make no data access; and `memory_map` builds `access_fault` with
`~bad_align`, so a misaligned access to an unmapped address reports `DATA_MISALIGNED`, not
`DATA_OUT_OF_RANGE`. The priority chain in `cpu_top` (illegal, fetch, data-misaligned, data fault) is
there for safety, and the mutation tests mark reordering it as an equivalent change
([verification.md](verification.md#6-mutation-testing)).

**Reset** is synchronous and active-high: `pc <= RESET_PC`, registers cleared, `halted` and
`trap_cause` cleared. A store executing in a reset cycle is suppressed (write enable and I/O strobe are
gated by `~rst`). The RAM and the instruction memory are not cleared by reset.

## I/O

`io_valid`, `io_addr`, `io_wdata` are outputs of `cpu_top`. While a legal word store to the I/O block
commits, `io_valid` is high and `io_addr` / `io_wdata` carry the address and value; the testbench
samples them at the clock edge. `+0` is PUTCHAR, `+4` is EXIT. This is simulation plumbing, not a
UART.

## Synthesis status

**Nothing here has been synthesised.** The RTL passes `iverilog -Wall` and Verilator `--lint-only -Wall`
without warnings, but no FPGA or ASIC tool has been run. Yosys, which the earlier TinyRV32 project tried,
cannot read the SystemVerilog package, and the behavioural 64-bit multiplier and 32-bit divider would
need to be replaced by multi-cycle units to reach a reasonable clock frequency.
