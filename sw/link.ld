/* Harvard memory map: code in the instruction memory, everything else in the data memory. */
ENTRY(_start)
MEMORY
{
    IMEM (rx)  : ORIGIN = 0x00000000, LENGTH = 32K
    DMEM (rw)  : ORIGIN = 0x10000000, LENGTH = 64K
}
SECTIONS
{
    .text   : { *(.text.start) *(.text .text.*) } > IMEM
    .rodata : { *(.rodata .rodata.* .srodata .srodata.*) . = ALIGN(4); } > DMEM
    .data   : { *(.data .data.* .sdata .sdata.*) . = ALIGN(4); } > DMEM
    .bss    : { __bss_start = .; *(.sbss .sbss.* .bss .bss.* COMMON) . = ALIGN(4); __bss_end = .; } > DMEM
    __stack_top = ORIGIN(DMEM) + LENGTH(DMEM);
    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) *(.eh_frame*) }
}
