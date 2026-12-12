// -----------------------------------------------------------------------------
// decoder.sv  -  instruction field extraction and instruction identification
//
// Purely combinational. Identifies which of the 45 implemented instructions the
// word is. Any word that is not EXACTLY one of them (opcode, funct3 and, where
// the format defines it, funct7) decodes to INSN_ILLEGAL. This includes FENCE,
// ECALL, EBREAK, the CSR instructions, the all-zero / all-one words, compressed
// encodings and every reserved encoding.
//
// funct7 is checked for R-type (base and M) and for the shift-immediates
// SLLI / SRLI / SRAI; for the other I-type instructions instr[31:25] is part of
// the immediate and is not checked.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module decoder
  import tinyrv32x_pkg::*;
(
  input  logic [31:0] instr,

  output logic [6:0]  opcode,
  output logic [4:0]  rd,
  output logic [4:0]  rs1,
  output logic [4:0]  rs2,
  output logic [2:0]  funct3,
  output logic [6:0]  funct7,

  output insn_e       insn,
  output logic        illegal
);

  assign opcode = instr[6:0];
  assign rd     = instr[11:7];
  assign funct3 = instr[14:12];
  assign rs1    = instr[19:15];
  assign rs2    = instr[24:20];
  assign funct7 = instr[31:25];

  always_comb begin
    insn = INSN_ILLEGAL;

    case (opcode)
      OPC_OP: begin
        case ({funct7, funct3})
          {7'b0000000, 3'b000}: insn = INSN_ADD;
          {7'b0100000, 3'b000}: insn = INSN_SUB;
          {7'b0000000, 3'b001}: insn = INSN_SLL;
          {7'b0000000, 3'b010}: insn = INSN_SLT;
          {7'b0000000, 3'b011}: insn = INSN_SLTU;
          {7'b0000000, 3'b100}: insn = INSN_XOR;
          {7'b0000000, 3'b101}: insn = INSN_SRL;
          {7'b0100000, 3'b101}: insn = INSN_SRA;
          {7'b0000000, 3'b110}: insn = INSN_OR;
          {7'b0000000, 3'b111}: insn = INSN_AND;
          {7'b0000001, 3'b000}: insn = INSN_MUL;
          {7'b0000001, 3'b001}: insn = INSN_MULH;
          {7'b0000001, 3'b010}: insn = INSN_MULHSU;
          {7'b0000001, 3'b011}: insn = INSN_MULHU;
          {7'b0000001, 3'b100}: insn = INSN_DIV;
          {7'b0000001, 3'b101}: insn = INSN_DIVU;
          {7'b0000001, 3'b110}: insn = INSN_REM;
          {7'b0000001, 3'b111}: insn = INSN_REMU;
          default:              insn = INSN_ILLEGAL;
        endcase
      end

      OPC_OP_IMM: begin
        case (funct3)
          3'b000: insn = INSN_ADDI;
          3'b010: insn = INSN_SLTI;
          3'b011: insn = INSN_SLTIU;
          3'b100: insn = INSN_XORI;
          3'b110: insn = INSN_ORI;
          3'b111: insn = INSN_ANDI;
          3'b001: if (funct7 == 7'b0000000) insn = INSN_SLLI;
          3'b101: begin
            if      (funct7 == 7'b0000000) insn = INSN_SRLI;
            else if (funct7 == 7'b0100000) insn = INSN_SRAI;
          end
          default: insn = INSN_ILLEGAL;
        endcase
      end

      OPC_LOAD: begin
        case (funct3)
          3'b000:  insn = INSN_LB;
          3'b001:  insn = INSN_LH;
          3'b010:  insn = INSN_LW;
          3'b100:  insn = INSN_LBU;
          3'b101:  insn = INSN_LHU;
          default: insn = INSN_ILLEGAL;
        endcase
      end

      OPC_STORE: begin
        case (funct3)
          3'b000:  insn = INSN_SB;
          3'b001:  insn = INSN_SH;
          3'b010:  insn = INSN_SW;
          default: insn = INSN_ILLEGAL;
        endcase
      end

      OPC_BRANCH: begin
        case (funct3)
          3'b000:  insn = INSN_BEQ;
          3'b001:  insn = INSN_BNE;
          3'b100:  insn = INSN_BLT;
          3'b101:  insn = INSN_BGE;
          3'b110:  insn = INSN_BLTU;
          3'b111:  insn = INSN_BGEU;
          default: insn = INSN_ILLEGAL;
        endcase
      end

      OPC_JAL:   insn = INSN_JAL;
      OPC_JALR:  if (funct3 == 3'b000) insn = INSN_JALR;
      OPC_LUI:   insn = INSN_LUI;
      OPC_AUIPC: insn = INSN_AUIPC;

      default:   insn = INSN_ILLEGAL;
    endcase
  end

  assign illegal = (insn == INSN_ILLEGAL);

endmodule

`default_nettype wire
