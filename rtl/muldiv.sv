// -----------------------------------------------------------------------------
// muldiv.sv  -  RV32M multiplier and divider (purely combinational)
//
// MUL    low 32 bits of rs1 * rs2
// MULH   high 32 bits of signed   * signed
// MULHSU high 32 bits of signed   * unsigned
// MULHU  high 32 bits of unsigned * unsigned
// DIV / DIVU / REM / REMU  with the RISC-V special cases:
//   x / 0 = all ones,  x % 0 = x,   INT_MIN / -1 = INT_MIN,  INT_MIN % -1 = 0.
//
// One shared 32x32 -> 64 multiplier (operands sign- or zero-extended according to
// the operation) and one unsigned 32-bit divider (signed division works on absolute
// values and fixes the signs afterwards; INT_MIN / -1 then comes out right on its own).
//
// `en` is high only while an M instruction executes. When it is low the operators
// see constant inputs, so they cost nothing: this matters for simulation speed,
// not for the logic. The unit is behavioural and finishes in one cycle, which keeps
// the CPU single-cycle but is far from what a real divider costs in clock period.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module muldiv
  import tinyrv32x_pkg::*;
(
  input  logic        en,
  input  logic [31:0] a,
  input  logic [31:0] b,
  input  md_op_e      op,
  output logic [31:0] result
);

  // ---- operation class ------------------------------------------------------
  logic is_div, mul_en, div_en, a_signed, b_signed;
  assign is_div   = (op == MD_DIV) | (op == MD_DIVU) | (op == MD_REM) | (op == MD_REMU);
  assign mul_en   = en & ~is_div;
  assign div_en   = en & is_div;
  assign a_signed = (op == MD_MUL) | (op == MD_MULH) | (op == MD_MULHSU);
  assign b_signed = (op == MD_MUL) | (op == MD_MULH);

  // ---- multiplier -----------------------------------------------------------
  logic        a_sign_bit, b_sign_bit;
  logic [31:0] ma, mb;
  logic [63:0] ma_x, mb_x, prod;
  assign a_sign_bit = a[31];
  assign b_sign_bit = b[31];
  assign ma   = mul_en ? a : 32'd0;
  assign mb   = mul_en ? b : 32'd0;
  assign ma_x = {{32{a_signed & a_sign_bit & mul_en}}, ma};
  assign mb_x = {{32{b_signed & b_sign_bit & mul_en}}, mb};
  assign prod = ma_x * mb_x;               // low 64 bits of the extended product = the exact product

  logic [31:0] prod_lo, prod_hi;           // slices in `assign`: Icarus 12 lacks const part-selects in always_comb
  assign prod_lo = prod[31:0];
  assign prod_hi = prod[63:32];

  // ---- divider --------------------------------------------------------------
  logic        div_signed, a_neg, b_neg, b_zero, q_neg;
  logic [31:0] abs_a, abs_b, da, db, uq, ur, q_val, r_val;
  assign div_signed = (op == MD_DIV) | (op == MD_REM);
  assign a_neg  = div_signed & a_sign_bit;
  assign b_neg  = div_signed & b_sign_bit;
  assign b_zero = (b == 32'd0);
  assign q_neg  = a_neg ^ b_neg;
  assign abs_a  = a_neg ? (32'd0 - a) : a;
  assign abs_b  = b_neg ? (32'd0 - b) : b;
  assign da     = div_en ? abs_a : 32'd0;
  assign db     = (div_en && !b_zero) ? abs_b : 32'd1;   // never divides by zero
  assign uq     = da / db;
  assign ur     = da % db;
  assign q_val  = q_neg ? (32'd0 - uq) : uq;
  assign r_val  = a_neg ? (32'd0 - ur) : ur;

  always_comb begin
    result = 32'd0;
    if (en) begin
      case (op)
        MD_MUL:    result = prod_lo;
        MD_MULH:   result = prod_hi;
        MD_MULHSU: result = prod_hi;
        MD_MULHU:  result = prod_hi;
        MD_DIV:    result = b_zero ? 32'hFFFF_FFFF : q_val;
        MD_DIVU:   result = b_zero ? 32'hFFFF_FFFF : uq;
        MD_REM:    result = b_zero ? a : r_val;
        MD_REMU:   result = b_zero ? a : ur;
        default:   result = 32'd0;
      endcase
    end
  end

endmodule

`default_nettype wire
