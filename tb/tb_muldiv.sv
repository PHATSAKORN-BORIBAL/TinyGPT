// -----------------------------------------------------------------------------
// tb_muldiv.sv  -  multiplier / divider against vectors from a Python reference model
//
// Each vector is 4 words: op (the funct3 of the M extension), a, b, expected result.
// The vectors include division by zero, INT_MIN / -1 and all sign combinations.
// Also checks that with en = 0 the result is 0.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_muldiv;
  import tinyrv32x_pkg::*;
  `include "tb_util.svh"

  localparam int MAXV = 50000;

  logic        en;
  logic [31:0] a, b, result;
  logic [2:0]  op_raw;
  md_op_e      op;
  assign op = md_op_e'(op_raw);

  muldiv dut (.en (en), .a (a), .b (b), .op (op), .result (result));

  logic [31:0] vec [0:4*MAXV-1];
  integer i, n, k;

  initial begin
    tb_begin("tb_muldiv");
    $readmemh("tb/data/muldiv_vectors.hex", vec);
    for (n = 0; n < MAXV && vec[4*n] !== 32'hxxxx_xxxx; n = n + 1) ;
    check_true("vector file loaded (>= 30000 vectors)", n >= 30000);

    en = 1'b1;
    for (i = 0; i < n; i = i + 1) begin
      op_raw = vec[4*i][2:0];
      a = vec[4*i+1];
      b = vec[4*i+2];
      #1;
      if (result !== vec[4*i+3])
        check_eq($sformatf("vector %0d: op %0d a=%08h b=%08h", i, op_raw, a, b), result, vec[4*i+3]);
      else
        tb_checks = tb_checks + 1;
    end

    // en = 0: the result must be 0 for every operation, also for operands that make the
    // enabled unit return non-zero (divide by zero gives all ones / the dividend).
    en = 1'b0;
    for (i = 0; i < 8; i = i + 1) begin
      op_raw = i[2:0];
      for (k = 0; k < 4; k = k + 1) begin
        a = (k[0]) ? 32'h8000_0000 : 32'h1234_5678;
        b = (k[1]) ? 32'd0 : 32'h0000_0005;
        #1;
        check_eq($sformatf("en = 0, op %0d, a=%08h b=%08h gives 0", i, a, b), result, 32'd0);
      end
    end
    $display("%0d multiply/divide vectors", n);
    tb_end;
  end
endmodule
