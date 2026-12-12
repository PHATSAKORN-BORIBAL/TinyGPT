// -----------------------------------------------------------------------------
// writeback.sv  -  register write-data select
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module writeback
  import tinyrv32x_pkg::*;
(
  input  wb_sel_e     wb_sel,
  input  logic [31:0] alu_result,
  input  logic [31:0] mem_data,
  input  logic [31:0] pc_plus4,
  input  logic [31:0] md_result,
  output logic [31:0] wb_data
);

  always_comb begin
    case (wb_sel)
      WB_ALU:  wb_data = alu_result;
      WB_MEM:  wb_data = mem_data;
      WB_PC4:  wb_data = pc_plus4;
      WB_MD:   wb_data = md_result;
      default: wb_data = 32'd0;
    endcase
  end

endmodule

`default_nettype wire
