// -----------------------------------------------------------------------------
// tb_alu.sv  -  ALU against vectors from a Python reference model (tb/data/alu_vectors.hex)
//
// Each vector is 4 words: op, a, b, expected result.  Also checks the zero flag, and that
// the undefined op codes 10..15 produce 0.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_alu;
  import tinyrv32x_pkg::*;
  `include "tb_util.svh"

  localparam int MAXV = 40000;

  logic [31:0] a, b, result;
  logic [3:0]  opcode_raw;
  logic        zero;
  alu_op_e     op;
  assign op = alu_op_e'(opcode_raw);

  alu dut (.a (a), .b (b), .op (op), .result (result), .zero (zero));

  logic [31:0] vec [0:4*MAXV-1];
  integer i, n;

  initial begin
    tb_begin("tb_alu");
    $readmemh("tb/data/alu_vectors.hex", vec);
    for (n = 0; n < MAXV && vec[4*n] !== 32'hxxxx_xxxx; n = n + 1) ;
    check_true("vector file loaded (>= 20000 vectors)", n >= 20000);

    for (i = 0; i < n; i = i + 1) begin
      opcode_raw = vec[4*i][3:0];
      a = vec[4*i+1];
      b = vec[4*i+2];
      #1;
      if (result !== vec[4*i+3])
        check_eq($sformatf("vector %0d: op %0d a=%08h b=%08h", i, opcode_raw, a, b), result, vec[4*i+3]);
      else
        tb_checks = tb_checks + 1;
      if (zero !== (vec[4*i+3] == 32'd0))
        check_true($sformatf("vector %0d: zero flag for result %08h", i, vec[4*i+3]), 1'b0);
      else
        tb_checks = tb_checks + 1;
    end

    // undefined op codes
    for (i = 10; i < 16; i = i + 1) begin
      opcode_raw = i[3:0];
      a = 32'hDEADBEEF;
      b = 32'h12345678;
      #1;
      check_eq($sformatf("undefined op %0d gives 0", i), result, 32'd0);
      check_true($sformatf("undefined op %0d sets zero", i), zero);
    end
    $display("%0d ALU vectors", n);
    tb_end;
  end
endmodule
