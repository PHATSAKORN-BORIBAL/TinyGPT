// -----------------------------------------------------------------------------
// tinyrv32x_pkg.sv
//
// Shared constants and enumerated types for TinyRV32X, the extended core.
// Must be compiled before every other RTL file.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

package tinyrv32x_pkg;

  // Major opcodes (instr[6:0])
  localparam logic [6:0] OPC_LOAD   = 7'b0000011;
  localparam logic [6:0] OPC_OP_IMM = 7'b0010011;
  localparam logic [6:0] OPC_AUIPC  = 7'b0010111;
  localparam logic [6:0] OPC_STORE  = 7'b0100011;
  localparam logic [6:0] OPC_OP     = 7'b0110011;   // base integer R-type and the M extension
  localparam logic [6:0] OPC_LUI    = 7'b0110111;
  localparam logic [6:0] OPC_BRANCH = 7'b1100011;
  localparam logic [6:0] OPC_JALR   = 7'b1100111;
  localparam logic [6:0] OPC_JAL    = 7'b1101111;

  // Identity of a decoded instruction: the 45 implemented instructions plus
  // INSN_ILLEGAL, which covers every other 32-bit word.
  typedef enum logic [5:0] {
    INSN_ILLEGAL = 6'd0,
    INSN_ADD     = 6'd1,  INSN_SUB    = 6'd2,  INSN_SLL   = 6'd3,  INSN_SLT  = 6'd4,
    INSN_SLTU    = 6'd5,  INSN_XOR    = 6'd6,  INSN_SRL   = 6'd7,  INSN_SRA  = 6'd8,
    INSN_OR      = 6'd9,  INSN_AND    = 6'd10,
    INSN_MUL     = 6'd11, INSN_MULH   = 6'd12, INSN_MULHSU = 6'd13, INSN_MULHU = 6'd14,
    INSN_DIV     = 6'd15, INSN_DIVU   = 6'd16, INSN_REM    = 6'd17, INSN_REMU  = 6'd18,
    INSN_ADDI    = 6'd19, INSN_SLTI   = 6'd20, INSN_SLTIU  = 6'd21, INSN_XORI  = 6'd22,
    INSN_ORI     = 6'd23, INSN_ANDI   = 6'd24, INSN_SLLI   = 6'd25, INSN_SRLI  = 6'd26,
    INSN_SRAI    = 6'd27,
    INSN_LUI     = 6'd28, INSN_AUIPC  = 6'd29,
    INSN_LB      = 6'd30, INSN_LH     = 6'd31, INSN_LW     = 6'd32, INSN_LBU   = 6'd33,
    INSN_LHU     = 6'd34,
    INSN_SB      = 6'd35, INSN_SH     = 6'd36, INSN_SW     = 6'd37,
    INSN_BEQ     = 6'd38, INSN_BNE    = 6'd39, INSN_BLT    = 6'd40, INSN_BGE   = 6'd41,
    INSN_BLTU    = 6'd42, INSN_BGEU   = 6'd43,
    INSN_JAL     = 6'd44, INSN_JALR   = 6'd45
  } insn_e;

  typedef enum logic [3:0] {
    ALU_ADD  = 4'd0, ALU_SUB = 4'd1, ALU_AND = 4'd2, ALU_OR  = 4'd3, ALU_XOR = 4'd4,
    ALU_SLT  = 4'd5, ALU_SLTU = 4'd6, ALU_SLL = 4'd7, ALU_SRL = 4'd8, ALU_SRA = 4'd9
  } alu_op_e;

  // ALU operand A source.
  typedef enum logic [1:0] { A_RS1 = 2'd0, A_PC = 2'd1, A_ZERO = 2'd2 } alu_a_sel_e;

  // Multiply / divide operation; the values equal the funct3 field of the M extension.
  typedef enum logic [2:0] {
    MD_MUL = 3'd0, MD_MULH = 3'd1, MD_MULHSU = 3'd2, MD_MULHU = 3'd3,
    MD_DIV = 3'd4, MD_DIVU = 3'd5, MD_REM    = 3'd6, MD_REMU  = 3'd7
  } md_op_e;

  typedef enum logic [2:0] { IMM_I = 3'd0, IMM_S = 3'd1, IMM_B = 3'd2, IMM_J = 3'd3, IMM_U = 3'd4 } imm_sel_e;

  typedef enum logic [1:0] { WB_ALU = 2'd0, WB_MEM = 2'd1, WB_PC4 = 2'd2, WB_MD = 2'd3 } wb_sel_e;

  // Width of a load / store.
  typedef enum logic [1:0] { SZ_B = 2'd0, SZ_H = 2'd1, SZ_W = 2'd2 } mem_size_e;

  // Trap causes. No CSRs and no exception vector: the first trap freezes the CPU.
  typedef enum logic [2:0] {
    TRAP_NONE              = 3'd0,
    TRAP_ILLEGAL_INSN      = 3'd1,  // not one of the 45 implemented instructions
    TRAP_FETCH_MISALIGNED  = 3'd2,  // taken branch / jump target not 4-byte aligned
    TRAP_DATA_MISALIGNED   = 3'd3,  // load/store address not aligned to its size
    TRAP_DATA_OUT_OF_RANGE = 3'd4   // no memory (or unsupported access type) at that address
  } trap_cause_e;

endpackage

`default_nettype wire
