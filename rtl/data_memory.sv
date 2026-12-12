// -----------------------------------------------------------------------------
// data_memory.sv  -  byte-addressable RAM with sub-word loads and stores
//
//  * WORDS 32-bit words (power of two), little-endian. addr[AW+1:2] selects the
//    word, addr[1:0] the byte lane. Address range checking is done by memory_map;
//    this module only looks at the low address bits.
//  * Read is combinational: rdata is the byte / halfword / word at addr, sign- or
//    zero-extended to 32 bits (LB LH LW LBU LHU).
//  * Write happens on the rising clock edge when `we` is high: SW replaces the
//    word, SH the addressed halfword, SB the addressed byte; other bytes are kept.
//  * Contents come from INIT_FILE ($readmemh, one 32-bit word per entry starting at
//    word 0) or zero. The CPU reset does not clear the RAM.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module data_memory
  import tinyrv32x_pkg::*;
#(
  parameter int WORDS     = 16384,
  parameter     INIT_FILE = ""      // untyped on purpose (Icarus 12 cannot bind `parameter string` through a hierarchy)
) (
  input  logic        clk,
  input  logic [31:0] addr,
  input  mem_size_e   size,
  input  logic        is_unsigned,
  input  logic [31:0] wdata,
  input  logic        we,
  output logic [31:0] rdata
);

  localparam int AW = $clog2(WORDS);

  logic [31:0] mem [0:WORDS-1];

  initial begin
    for (int i = 0; i < WORDS; i++) mem[i] = 32'd0;
    if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
  end

  logic [AW-1:0] widx;
  logic [1:0]    lane;
  logic [31:0]   word;
  assign widx = addr[AW+1:2];
  assign lane = addr[1:0];
  assign word = mem[widx];

  // ---- slices (kept in `assign` statements: Icarus 12 does not support constant
  //      part-selects of signals inside always_comb) --------------------------
  logic [7:0]  w_b0, w_b1, w_b2, w_b3, s_b;
  logic [15:0] w_h0, w_h1, s_h;
  assign w_b0 = word[7:0];
  assign w_b1 = word[15:8];
  assign w_b2 = word[23:16];
  assign w_b3 = word[31:24];
  assign w_h0 = word[15:0];
  assign w_h1 = word[31:16];
  assign s_b  = wdata[7:0];
  assign s_h  = wdata[15:0];

  logic        lane1, ld_b7, ld_h15;
  logic [7:0]  ld_b;
  logic [15:0] ld_h;
  assign lane1  = lane[1];
  assign ld_b7  = ld_b[7];
  assign ld_h15 = ld_h[15];
  always_comb begin
    case (lane)
      2'd0:    ld_b = w_b0;
      2'd1:    ld_b = w_b1;
      2'd2:    ld_b = w_b2;
      default: ld_b = w_b3;
    endcase
    ld_h = lane1 ? w_h1 : w_h0;
  end

  always_comb begin
    case (size)
      SZ_B:    rdata = is_unsigned ? {24'd0, ld_b} : {{24{ld_b7}}, ld_b};
      SZ_H:    rdata = is_unsigned ? {16'd0, ld_h} : {{16{ld_h15}}, ld_h};
      default: rdata = word;
    endcase
  end

  // ---- store merge ----------------------------------------------------------
  logic [31:0] new_word;
  always_comb begin
    new_word = wdata;
    case (size)
      SZ_B: begin
        case (lane)
          2'd0:    new_word = {w_b3, w_b2, w_b1, s_b};
          2'd1:    new_word = {w_b3, w_b2, s_b, w_b0};
          2'd2:    new_word = {w_b3, s_b, w_b1, w_b0};
          default: new_word = {s_b, w_b2, w_b1, w_b0};
        endcase
      end
      SZ_H:    new_word = lane1 ? {s_h, w_h0} : {w_h1, s_h};
      default: new_word = wdata;
    endcase
  end

  always_ff @(posedge clk) begin
    if (we) mem[widx] <= new_word;
  end

  logic unused_ok;
  assign unused_ok = &{1'b0, addr[31:AW+2]};

endmodule

`default_nettype wire
