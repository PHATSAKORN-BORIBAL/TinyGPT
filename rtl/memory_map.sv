// -----------------------------------------------------------------------------
// memory_map.sv  -  data-side address decode and access checking
//
//   DMEM_BASE .. +4*DMEM_WORDS-1   data RAM (all sizes, loads and stores)
//   IO_BASE   .. +7                memory-mapped I/O, aligned word STORES only
//                                    +0 PUTCHAR, +4 EXIT (handled by the testbench)
//   anything else                  no memory (the instruction memory is not readable
//                                  as data: Harvard architecture)
//
// misaligned   : a halfword access with addr[0] set, or a word access with
//                addr[1:0] != 0.
// access_fault : an aligned access to an address with no memory, or an access type
//                the target does not support (a load or sub-word store to I/O).
// Both are only raised while a load or store is executing.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module memory_map
  import tinyrv32x_pkg::*;
#(
  parameter int          DMEM_WORDS = 16384,           // power of two
  parameter logic [31:0] DMEM_BASE  = 32'h1000_0000,   // multiple of 4*DMEM_WORDS
  parameter logic [31:0] IO_BASE    = 32'h2000_0000    // multiple of 8
) (
  input  logic [31:0] addr,
  input  mem_size_e   size,
  input  logic        is_load,
  input  logic        is_store,
  output logic        sel_dmem,       // a legal-or-not access that targets the data RAM
  output logic        io_store,       // a legal word store to the I/O block
  output logic        misaligned,
  output logic        access_fault
);

  localparam int AW = $clog2(DMEM_WORDS);

  initial begin
    if ((DMEM_BASE & ((DMEM_WORDS * 4) - 1)) != 0) $fatal(1, "memory_map: DMEM_BASE must be a multiple of the RAM size");
    if ((IO_BASE & 32'h7) != 0)                    $fatal(1, "memory_map: IO_BASE must be a multiple of 8");
  end

  logic access, in_dmem, in_io, bad_align, io_ok;
  assign access    = is_load | is_store;
  assign in_dmem   = ((addr >> (AW + 2)) == (DMEM_BASE >> (AW + 2)));
  assign in_io     = ((addr >> 3) == (IO_BASE >> 3));
  assign bad_align = ((size == SZ_H) & addr[0]) | ((size == SZ_W) & (addr[1:0] != 2'b00));

  assign misaligned   = access & bad_align;
  assign sel_dmem     = access & in_dmem;
  assign io_ok        = in_io & is_store & (size == SZ_W);
  assign io_store     = io_ok & ~bad_align;
  assign access_fault = access & ~bad_align & ~(in_dmem | io_ok);

endmodule

`default_nettype wire
