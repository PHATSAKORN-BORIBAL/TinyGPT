#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# build_gpt.sh OUTDIR N_NAMES [SEED]
#
# Cross-compiles the GPT demo (sw/) for the CPU and writes into OUTDIR:
#   gpt.elf         the linked program
#   gpt.imem.hex    instruction-memory image   ($readmemh, 4096 words)
#   gpt.dmem.hex    data-memory image          ($readmemh, 16384 words)
#   gpt.expected    what the SAME C code prints when compiled for the host
#
# The linker script puts .text at 0 (instruction memory) and .rodata/.data/.bss at
# 0x1000_0000 (data memory); this script refuses to continue if the layout is different.
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")/.."

out="$1"
n_names="$2"
seed="${3:-0x2545F491u}"
CC="${RVCC:-riscv64-unknown-elf-gcc}"
OBJCOPY="${RVOBJCOPY:-riscv64-unknown-elf-objcopy}"
OBJDUMP="${RVOBJDUMP:-riscv64-unknown-elf-objdump}"
HOSTCC="${HOSTCC:-gcc}"
PYTHON="${PYTHON:-python3}"
IMEM_WORDS=4096
DMEM_WORDS=16384

mkdir -p "$out"

"$CC" -march=rv32im -mabi=ilp32 -O2 -ffreestanding -nostdlib -mno-relax -msmall-data-limit=0 -fno-pic \
      -Wall -Wextra -DN_NAMES="$n_names" -DSEED="$seed" -T sw/link.ld \
      sw/crt0.S sw/main_rv.c sw/demo.c sw/gpt.c sw/rt.c -o "$out/gpt.elf" -lgcc

# layout check: name, VMA (hex), size (hex)
read -r text_vma text_size < <("$OBJDUMP" -h "$out/gpt.elf" | awk '$2==".text"   {print $4, $3}')
read -r ro_vma ro_size     < <("$OBJDUMP" -h "$out/gpt.elf" | awk '$2==".rodata" {print $4, $3}')
if [ "$((16#$text_vma))" -ne 0 ] || [ "$((16#$ro_vma))" -ne $((16#10000000)) ]; then
  echo "error: unexpected layout: .text at 0x$text_vma, .rodata at 0x$ro_vma" >&2
  exit 1
fi

"$OBJCOPY" -O binary -j .text "$out/gpt.elf" "$out/gpt.text.bin"
"$OBJCOPY" -O binary -j .rodata -j .data "$out/gpt.elf" "$out/gpt.data.bin"
"$PYTHON" scripts/bin2hex.py "$out/gpt.text.bin" "$out/gpt.imem.hex" --words "$IMEM_WORDS"
"$PYTHON" scripts/bin2hex.py "$out/gpt.data.bin" "$out/gpt.dmem.hex" --words "$DMEM_WORDS"

"$HOSTCC" -O2 -std=c11 -fwrapv -o "$out/gpt_host" sw/main_host.c sw/demo.c sw/gpt.c
"$out/gpt_host" gen "$n_names" "${seed%u}" > "$out/gpt.expected"

echo "built $out: $n_names names, .text $((16#$text_size)) bytes, .rodata $((16#$ro_size)) bytes"
