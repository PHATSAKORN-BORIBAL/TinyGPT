// -----------------------------------------------------------------------------
// instruction_memory.sv  -  word-addressed ROM with combinational read
//
//  * WORDS 32-bit words (WORDS must be a power of two). Default 256 = 1 KiB.
//  * `addr` is a BYTE address; addr[1:0] are ignored (fetch addresses are
//    always 4-byte aligned, see cpu_top).
//  * Contents come from INIT_FILE ($readmemh format, one 32-bit word per
//    entry). Words not covered by the file are 0x00000000, which is an illegal
//    instruction, so running off the end of a program traps.
//  * A fetch outside [0, 4*WORDS) returns 0x00000000 (illegal instruction)
//    instead of aliasing back into the memory.
//
// The array is initialised in an `initial` block, which is how FPGA tool flows
// infer a ROM image. It is a simulation/FPGA memory model, not reset logic.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module instruction_memory #(
  parameter int WORDS     = 256,
  parameter     INIT_FILE = ""      // untyped on purpose: Icarus 12 cannot bind a `parameter string` passed down a hierarchy
) (
  input  logic [31:0] addr,
  output logic [31:0] instr
);

  localparam int AW = $clog2(WORDS);

  logic [31:0] mem [0:WORDS-1];

  initial begin
    for (int i = 0; i < WORDS; i++) mem[i] = 32'd0;
    if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
  end

  logic in_range;
  assign in_range = ((addr >> (AW + 2)) == 32'd0);

  assign instr = in_range ? mem[addr[AW+1:2]] : 32'd0;

endmodule

`default_nettype wire
