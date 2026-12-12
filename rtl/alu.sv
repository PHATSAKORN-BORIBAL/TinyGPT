// -----------------------------------------------------------------------------
// alu.sv  -  32-bit combinational ALU
//
// ADD / SUB wrap modulo 2^32.  SLT is signed, SLTU unsigned.  Shifts use the
// low 5 bits of b as the shift amount; SRA is an arithmetic right shift.
// `zero` is high when the result is all zeros (used by BEQ / BNE).
// Undefined op codes produce 0.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module alu
  import tinyrv32x_pkg::*;
(
  input  logic [31:0] a,
  input  logic [31:0] b,
  input  alu_op_e     op,
  output logic [31:0] result,
  output logic        zero
);

  logic [4:0] shamt;
  assign shamt = b[4:0];

  always_comb begin
    case (op)
      ALU_ADD:  result = a + b;
      ALU_SUB:  result = a - b;
      ALU_AND:  result = a & b;
      ALU_OR:   result = a | b;
      ALU_XOR:  result = a ^ b;
      ALU_SLT:  result = {31'd0, ($signed(a) < $signed(b))};
      ALU_SLTU: result = {31'd0, (a < b)};
      ALU_SLL:  result = a << shamt;
      ALU_SRL:  result = a >> shamt;
      ALU_SRA:  result = $unsigned($signed(a) >>> shamt);
      default:  result = 32'd0;
    endcase
  end

  assign zero = (result == 32'd0);

  logic unused_ok;
  assign unused_ok = &{1'b0, b[31:5]};

endmodule

`default_nettype wire
