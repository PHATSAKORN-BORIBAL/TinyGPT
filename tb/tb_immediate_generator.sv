// -----------------------------------------------------------------------------
// tb_immediate_generator.sv  -  I / S / B / J / U immediates
//
// Instruction words are built by the Python encoders in scripts/isa.py (which are
// cross-checked against the GNU assembler) from a chosen immediate; the generator must
// return that immediate sign-extended.  Vectors (3 words): instruction, imm_sel, expected.
// Includes the extremes of every format.  Undefined selects 5..7 must give 0.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_immediate_generator;
  import tinyrv32x_pkg::*;
  `include "tb_util.svh"

  localparam int MAXV = 20000;

  logic [31:0] instr, imm;
  logic [2:0]  sel_raw;
  imm_sel_e    sel;
  assign sel = imm_sel_e'(sel_raw);

  immediate_generator dut (.instr (instr), .imm_sel (sel), .imm (imm));

  logic [31:0] vec [0:3*MAXV-1];
  integer i, n;

  initial begin
    tb_begin("tb_immediate_generator");
    $readmemh("tb/data/immgen_vectors.hex", vec);
    for (n = 0; n < MAXV && vec[3*n] !== 32'hxxxx_xxxx; n = n + 1) ;
    check_true("vector file loaded (>= 10000 vectors)", n >= 10000);
    for (i = 0; i < n; i = i + 1) begin
      instr   = vec[3*i];
      sel_raw = vec[3*i+1][2:0];
      #1;
      if (imm !== vec[3*i+2])
        check_eq($sformatf("vector %0d: word %08h sel %0d", i, instr, sel_raw), imm, vec[3*i+2]);
      else
        tb_checks = tb_checks + 1;
    end
    for (i = 5; i < 8; i = i + 1) begin
      instr   = 32'hFFFF_FFFF;
      sel_raw = i[2:0];
      #1;
      check_eq($sformatf("undefined imm_sel %0d gives 0", i), imm, 32'd0);
    end
    $display("%0d immediate vectors", n);
    tb_end;
  end
endmodule
