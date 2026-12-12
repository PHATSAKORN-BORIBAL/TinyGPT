// -----------------------------------------------------------------------------
// immediate_generator.sv  -  I / S / B / J / U immediates (sign-extended)
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module immediate_generator
  import tinyrv32x_pkg::*;
(
  input  logic [31:0] instr,
  input  imm_sel_e    imm_sel,
  output logic [31:0] imm
);

  logic [31:0] imm_i, imm_s, imm_b, imm_j, imm_u;
  assign imm_i = {{20{instr[31]}}, instr[31:20]};
  assign imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
  assign imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
  assign imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};
  assign imm_u = {instr[31:12], 12'd0};

  logic unused_ok;
  assign unused_ok = &{1'b0, instr[6:0]};

  always_comb begin
    case (imm_sel)
      IMM_I:   imm = imm_i;
      IMM_S:   imm = imm_s;
      IMM_B:   imm = imm_b;
      IMM_J:   imm = imm_j;
      IMM_U:   imm = imm_u;
      default: imm = 32'd0;
    endcase
  end

endmodule

`default_nettype wire
