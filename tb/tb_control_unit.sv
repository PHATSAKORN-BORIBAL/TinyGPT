// -----------------------------------------------------------------------------
// tb_control_unit.sv  -  control signals for every insn code 0..63
//
// tb/data/control_expect.hex holds, per code, the expected packed control word and a
// care mask (signals that do not matter for an instruction, e.g. the immediate select
// of an R-type, are not checked).  Codes 46..63 are not valid instructions and must
// behave like INSN_ILLEGAL: no register write, no memory access, no branch, no jump.
// Packed layout (same as scripts/gen_vectors.py):
//   reg_write[0] a_sel[2:1] src_imm[3] alu_op[7:4] md_op[10:8] imm_sel[13:11] mem_read[14]
//   mem_write[15] mem_size[17:16] mem_unsigned[18] wb_sel[20:19] branch[21] br_use_zero[22]
//   br_invert[23] jump[24] jalr[25]
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_control_unit;
  import tinyrv32x_pkg::*;
  `include "tb_util.svh"

  logic [5:0]  code;
  insn_e       insn;
  assign insn = insn_e'(code);

  logic        reg_write, alu_src_imm, mem_read, mem_write, mem_unsigned, branch, br_use_zero, br_invert, jump, jalr;
  alu_a_sel_e  alu_a_sel;
  alu_op_e     alu_op;
  md_op_e      md_op;
  imm_sel_e    imm_sel;
  mem_size_e   mem_size;
  wb_sel_e     wb_sel;

  control_unit dut (
    .insn (insn), .reg_write (reg_write), .alu_a_sel (alu_a_sel), .alu_src_imm (alu_src_imm), .alu_op (alu_op),
    .md_op (md_op), .imm_sel (imm_sel), .mem_read (mem_read), .mem_write (mem_write), .mem_size (mem_size),
    .mem_unsigned (mem_unsigned), .wb_sel (wb_sel), .branch (branch), .br_use_zero (br_use_zero),
    .br_invert (br_invert), .jump (jump), .jalr (jalr)
  );

  logic [31:0] packed_w, tbl [0:3*64-1];
  assign packed_w = {6'd0, jalr, jump, br_invert, br_use_zero, branch, wb_sel, mem_unsigned, mem_size, mem_write,
                     mem_read, imm_sel, md_op, alu_op, alu_src_imm, alu_a_sel, reg_write};

  integer c;
  initial begin
    tb_begin("tb_control_unit");
    $readmemh("tb/data/control_expect.hex", tbl);
    for (c = 0; c < 64; c = c + 1) begin
      code = c[5:0];
      #1;
      check_eq($sformatf("code %0d: controls (masked) differ at bits", c),
               (packed_w ^ tbl[3*c]) & tbl[3*c+1], 32'd0);
      // Independent of the table: invalid / illegal codes must have no side effects at all.
      if (c == 0 || c > 45)
        check_eq($sformatf("code %0d: no side effects", c),
                 {reg_write, mem_read, mem_write, branch, jump, jalr}, 32'd0);
    end
    tb_end;
  end
endmodule
