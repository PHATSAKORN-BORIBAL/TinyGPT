// -----------------------------------------------------------------------------
// tb_decoder.sv  -  instruction decoder
//
//  1. EXHAUSTIVE: every one of the 2^17 combinations of opcode[6:0], funct3 and funct7
//     (random rd/rs1/rs2 each time) must decode to the instruction in
//     tb/data/decoder_expect.hex -- exactly 5781 combinations are accepted -- and
//     everything else must be INSN_ILLEGAL with `illegal` high.
//  2. 124k words (valid encodings with random operands, single-bit corruptions of valid
//     encodings, random words) against tb/data/decoder_random.hex.
//  3. The field outputs (opcode, rd, rs1, rs2, funct3, funct7) for those words.
// Expected values come from the Python table scripts/isa.py, which is cross-checked
// against the GNU assembler.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_decoder;
  import tinyrv32x_pkg::*;
  `include "tb_util.svh"

  logic [31:0] instr;
  logic [6:0]  opcode, funct7;
  logic [4:0]  rd, rs1, rs2;
  logic [2:0]  funct3;
  insn_e       insn;
  logic        illegal;

  decoder dut (.instr (instr), .opcode (opcode), .rd (rd), .rs1 (rs1), .rs2 (rs2), .funct3 (funct3),
               .funct7 (funct7), .insn (insn), .illegal (illegal));

  logic [31:0] table_exp [0:(1<<17)-1];
  logic [31:0] rvec [0:2*130000-1];
  integer idx, i, n, accepted;
  logic [31:0] w;
  logic [5:0]  want;

  initial begin
    tb_begin("tb_decoder");
    $readmemh("tb/data/decoder_expect.hex", table_exp);
    $readmemh("tb/data/decoder_random.hex", rvec);

    // ---- 1. exhaustive sweep -------------------------------------------------
    accepted = 0;
    for (idx = 0; idx < (1 << 17); idx = idx + 1) begin
      w = rnd32();
      w[6:0]   = idx[6:0];
      w[14:12] = idx[9:7];
      w[31:25] = idx[16:10];
      instr = w;
      #1;
      want = table_exp[idx][5:0];
      if (want != 6'd0) accepted = accepted + 1;
      if (insn !== insn_e'(want))
        check_eq($sformatf("opcode=%b funct3=%b funct7=%b: insn code", idx[6:0], idx[9:7], idx[16:10]), {26'd0, insn}, {26'd0, want});
      else
        tb_checks = tb_checks + 1;
      if (illegal !== (want == 6'd0))
        check_true($sformatf("opcode=%b funct3=%b funct7=%b: illegal flag", idx[6:0], idx[9:7], idx[16:10]), 1'b0);
      else
        tb_checks = tb_checks + 1;
    end
    check_eq("number of accepted (opcode, funct3, funct7) combinations", accepted, 32'd5781);

    // ---- 2. + 3. word vectors ---------------------------------------------------
    for (n = 0; n < 130000 && rvec[2*n] !== 32'hxxxx_xxxx; n = n + 1) ;
    check_true("random-word vector file loaded (>= 100000 words)", n >= 100000);
    for (i = 0; i < n; i = i + 1) begin
      instr = rvec[2*i];
      #1;
      want = rvec[2*i+1][5:0];
      if (insn !== insn_e'(want) || illegal !== (want == 6'd0))
        check_eq($sformatf("word %08h: insn code (illegal=%b)", instr, illegal), {26'd0, insn}, {26'd0, want});
      else
        tb_checks = tb_checks + 1;
      if (opcode !== instr[6:0] || rd !== instr[11:7] || funct3 !== instr[14:12] ||
          rs1 !== instr[19:15] || rs2 !== instr[24:20] || funct7 !== instr[31:25])
        check_true($sformatf("word %08h: field extraction", instr), 1'b0);
      else
        tb_checks = tb_checks + 1;
    end
    $display("exhaustive sweep of 131072 combinations (%0d accepted) and %0d word vectors", accepted, n);
    tb_end;
  end
endmodule
