// -----------------------------------------------------------------------------
// program_counter.sv  -  PC register and sequential next-PC
//
// pc <= RESET_PC on reset; otherwise, when `advance` is high, pc <= target if
// `take_target` else pc + 4. The target (branch / JAL / JALR) is computed by
// cpu_top.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module program_counter #(
  parameter logic [31:0] RESET_PC = 32'h0000_0000
) (
  input  logic        clk,
  input  logic        rst,
  input  logic        advance,
  input  logic        take_target,
  input  logic [31:0] target,
  output logic [31:0] pc,
  output logic [31:0] pc_plus4
);

  assign pc_plus4 = pc + 32'd4;

  always_ff @(posedge clk) begin
    if (rst)          pc <= RESET_PC;
    else if (advance) pc <= take_target ? target : pc_plus4;
  end

endmodule

`default_nettype wire
