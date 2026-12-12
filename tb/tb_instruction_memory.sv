// -----------------------------------------------------------------------------
// tb_instruction_memory.sv  -  the instruction memory on its own (16 words)
//
//  * a memory without an init file reads as all zeros (and 0 is an illegal instruction)
//  * words that are written read back at their own address
//  * a fetch past the end returns 0 and never aliases back into the memory
//    (checked with non-zero words at both ends, so aliasing would be visible)
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_instruction_memory;
  `include "tb_util.svh"

  logic [31:0] addr, instr;
  instruction_memory #(.WORDS(16)) dut (.addr (addr), .instr (instr));

  integer w;
  logic [31:0] probes [0:9];

  initial begin
    tb_begin("tb_instruction_memory");

    for (w = 0; w < 16; w = w + 1) begin
      addr = w * 4;
      #1;
      check_eq($sformatf("unwritten word %0d reads 0", w), instr, 32'd0);
    end

    dut.mem[0]  = 32'hDEAD_BEEF;
    dut.mem[1]  = 32'h0000_0013;
    dut.mem[15] = 32'hCAFE_F00D;
    addr = 32'd0;  #1; check_eq("word 0",  instr, 32'hDEAD_BEEF);
    addr = 32'd4;  #1; check_eq("word 1",  instr, 32'h0000_0013);
    addr = 32'd8;  #1; check_eq("word 2 (still 0)", instr, 32'd0);
    addr = 32'd60; #1; check_eq("word 15", instr, 32'hCAFE_F00D);

    // addresses past the end (64 bytes): every one must read 0, none may wrap around
    probes[0] = 32'd64;
    probes[1] = 32'd68;
    probes[2] = 32'd124;                 // 64 + 60: would alias word 15
    probes[3] = 32'd128;
    probes[4] = 32'h0000_4000;
    probes[5] = 32'h1000_0000;
    probes[6] = 32'h2000_0000;
    probes[7] = 32'h8000_0000;
    probes[8] = 32'hFFFF_FFC0;
    probes[9] = 32'hFFFF_FFFC;
    for (w = 0; w < 10; w = w + 1) begin
      addr = probes[w];
      #1;
      check_eq($sformatf("fetch at 0x%08h (outside the memory) reads 0", probes[w]), instr, 32'd0);
    end

    // the aliasing test above is only meaningful if word 0 is non-zero, so check that too
    addr = 32'd64;  #1; check_true("(sanity) word 0 is non-zero while 64 reads 0", dut.mem[0] != 32'd0 && instr == 32'd0);
    tb_end;
  end
endmodule
