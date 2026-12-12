# Instruction-set support

TinyRV32X implements **45 instructions: RV32I without `FENCE`, `ECALL`, `EBREAK` and the CSR
instructions (37 instructions), plus the eight M-extension operations**. It is **not** a complete
RV32I core and does not claim compliance; no RISC-V compliance suite has been run against it
(see [verification.md](verification.md#7-what-is-not-verified)).

Every other 32-bit word is **illegal** and traps (see [architecture.md](architecture.md#traps)).
The decoder is strict: reserved `funct7` / `funct3` combinations are rejected, not ignored. The
accepted (opcode, funct3, funct7) combinations are exactly 5,781 of the 131,072 possible ones, and
`tb_decoder` sweeps all of them.

## Implemented

| Group | Instructions |
|---|---|
| Register-register ALU | `add sub sll slt sltu xor srl sra or and` |
| Register-immediate ALU | `addi slti sltiu xori ori andi slli srli srai` |
| Upper immediates | `lui auipc` |
| Loads | `lb lh lw lbu lhu` |
| Stores | `sb sh sw` |
| Branches | `beq bne blt bge bltu bgeu` |
| Jumps | `jal jalr` |
| M extension | `mul mulh mulhsu mulhu div divu rem remu` |

## Not implemented (decode as illegal and trap)

* `fence`, `ecall`, `ebreak`, `fence.i`, `wfi`, `mret`, `sret`, and all `csr*` instructions
* every other extension: A (atomics), C (compressed), F/D (floating point), B, V, ...
* privilege modes, interrupts, virtual memory, PMP, performance counters, `misa`, `mhartid`, ...

Because there are no CSRs, a trap does not vector anywhere: the CPU halts (see below). A program
that needs `ecall` for its exit must use the memory-mapped exit register instead.

## Semantics worth knowing

| Topic | Behaviour |
|---|---|
| Shifts | amount = low 5 bits of rs2 / the immediate. `slli/srli/srai` require `funct7` = `0000000` / `0000000` / `0100000`, anything else is illegal |
| `slt`, `blt`, `bge` | signed; `sltu`, `bltu`, `bgeu` unsigned |
| `mulh`, `mulhsu`, `mulhu` | upper 32 bits of signed x signed, signed x unsigned, unsigned x unsigned |
| `div`, `divu` | division by zero returns all ones; `INT_MIN / -1 = INT_MIN`; quotient rounds toward zero |
| `rem`, `remu` | remainder by zero returns the dividend; `INT_MIN % -1 = 0`; `rem` has the sign of the dividend |
| `jalr` | target = `(rs1 + imm) & ~1`, `funct3` must be 0; rd receives pc+4 (written after the target is computed, so `rd == rs1` works) |
| `jal`, branches | target = pc + immediate, must be 4-byte aligned **when taken** |
| Misaligned target | a *taken* branch / `jal` / `jalr` whose target has bit 1 set traps (`FETCH_MISALIGNED`); a branch that is not taken never traps, whatever its offset |
| `lui`, `auipc` | `auipc` adds the immediate to the address of the instruction itself |
| Loads and stores | address = rs1 + sign-extended immediate; halfword accesses need 2-byte, word accesses 4-byte alignment, otherwise `DATA_MISALIGNED` (the RISC-V specification allows an implementation to trap on misaligned accesses) |
| `x0` | always reads 0; writes are discarded |

## Memory map

| Region | Address range | Access |
|---|---|---|
| Instruction memory | `0x0000_0000` + 16 KiB (4096 words) | fetch only. A **load or store to it is an access fault**; a fetch beyond it returns 0, which is illegal |
| Data RAM | `0x1000_0000` + 64 KiB (16384 words) | load, store, all sizes |
| I/O block | `0x2000_0000` .. `+7` | aligned **word stores only**: `+0` PUTCHAR (low byte is the character), `+4` EXIT (the value is the exit code). Loads, byte/halfword stores and misaligned stores are faults |
| anything else | | `DATA_OUT_OF_RANGE` |

Instruction memory is separate from data memory (Harvard), so a program cannot read its own code.
Constants (the model weights) live in the data RAM, placed there by the linker script `sw/link.ld`.

This map is specific to this project; it is not a standard RISC-V platform.

## Instructions the GPT demo executes

The compiled GPT program uses 32 of the 45 instructions; the others are exercised by the
directed and random programs only. `python3 scripts/coverage.py` prints the exact numbers
([verification.md](verification.md#5-instruction-coverage)).
