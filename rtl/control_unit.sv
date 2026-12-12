// -----------------------------------------------------------------------------
// control_unit.sv  -  maps the decoded instruction to datapath control signals
//
// INSN_ILLEGAL drives every side-effecting signal low, so an unimplemented
// instruction can never write a register, write memory or redirect the PC even
// before the CPU-level trap logic gates it.
//
//  group         reg_write a_sel src_imm alu_op      imm  mem      wb     branch / jump
//  R-type base      1      RS1    0      per-op       -    -       ALU     -
//  R-type M         1      RS1    0      -            -    -       MD      -
//  OP-IMM           1      RS1    1      per-op       I    -       ALU     -
//  LUI              1      ZERO   1      ADD          U    -       ALU     -
//  AUIPC            1      PC     1      ADD          U    -       ALU     -
//  loads            1      RS1    1      ADD          I    read    MEM     -
//  stores           0      RS1    1      ADD          S    write   -       -
//  BEQ / BNE        0      RS1    0      SUB          B    -       -       branch, cond = zero
//  BLT / BGE        0      RS1    0      SLT          B    -       -       branch, cond = result[0]
//  BLTU / BGEU      0      RS1    0      SLTU         B    -       -       branch, cond = result[0]
//  JAL              1      -      -      -            J    -       PC+4    jump
//  JALR             1      RS1    1      ADD          I    -       PC+4    jalr (target = rs1+imm, bit 0 cleared)
//
// For branches `br_invert` selects the negated condition (BNE, BGE, BGEU).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module control_unit
  import tinyrv32x_pkg::*;
(
  input  insn_e       insn,

  output logic        reg_write,
  output alu_a_sel_e  alu_a_sel,
  output logic        alu_src_imm,    // 1: ALU operand B = immediate, 0: rs2
  output alu_op_e     alu_op,
  output md_op_e      md_op,
  output imm_sel_e    imm_sel,
  output logic        mem_read,
  output logic        mem_write,
  output mem_size_e   mem_size,
  output logic        mem_unsigned,   // zero-extend sub-word loads
  output wb_sel_e     wb_sel,
  output logic        branch,         // conditional branch
  output logic        br_use_zero,    // condition source: 1 = ALU zero flag, 0 = ALU result bit 0
  output logic        br_invert,
  output logic        jump,           // JAL
  output logic        jalr
);

  always_comb begin
    // Safe defaults: no architectural side effects.
    reg_write    = 1'b0;
    alu_a_sel    = A_RS1;
    alu_src_imm  = 1'b0;
    alu_op       = ALU_ADD;
    md_op        = MD_MUL;
    imm_sel      = IMM_I;
    mem_read     = 1'b0;
    mem_write    = 1'b0;
    mem_size     = SZ_W;
    mem_unsigned = 1'b0;
    wb_sel       = WB_ALU;
    branch       = 1'b0;
    br_use_zero  = 1'b0;
    br_invert    = 1'b0;
    jump         = 1'b0;
    jalr         = 1'b0;

    case (insn)
      // ---- R-type, base ---------------------------------------------------
      INSN_ADD:  begin reg_write = 1'b1; alu_op = ALU_ADD;  end
      INSN_SUB:  begin reg_write = 1'b1; alu_op = ALU_SUB;  end
      INSN_SLL:  begin reg_write = 1'b1; alu_op = ALU_SLL;  end
      INSN_SLT:  begin reg_write = 1'b1; alu_op = ALU_SLT;  end
      INSN_SLTU: begin reg_write = 1'b1; alu_op = ALU_SLTU; end
      INSN_XOR:  begin reg_write = 1'b1; alu_op = ALU_XOR;  end
      INSN_SRL:  begin reg_write = 1'b1; alu_op = ALU_SRL;  end
      INSN_SRA:  begin reg_write = 1'b1; alu_op = ALU_SRA;  end
      INSN_OR:   begin reg_write = 1'b1; alu_op = ALU_OR;   end
      INSN_AND:  begin reg_write = 1'b1; alu_op = ALU_AND;  end

      // ---- R-type, M extension --------------------------------------------
      INSN_MUL:    begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_MUL;    end
      INSN_MULH:   begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_MULH;   end
      INSN_MULHSU: begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_MULHSU; end
      INSN_MULHU:  begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_MULHU;  end
      INSN_DIV:    begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_DIV;    end
      INSN_DIVU:   begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_DIVU;   end
      INSN_REM:    begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_REM;    end
      INSN_REMU:   begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_REMU;   end

      // ---- I-type ALU -----------------------------------------------------
      INSN_ADDI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_ADD;  end
      INSN_SLTI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_SLT;  end
      INSN_SLTIU: begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_SLTU; end
      INSN_XORI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_XOR;  end
      INSN_ORI:   begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_OR;   end
      INSN_ANDI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_AND;  end
      INSN_SLLI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_SLL;  end
      INSN_SRLI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_SRL;  end
      INSN_SRAI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_SRA;  end

      // ---- Upper immediates -----------------------------------------------
      INSN_LUI:   begin reg_write = 1'b1; alu_a_sel = A_ZERO; alu_src_imm = 1'b1; imm_sel = IMM_U; end
      INSN_AUIPC: begin reg_write = 1'b1; alu_a_sel = A_PC;   alu_src_imm = 1'b1; imm_sel = IMM_U; end

      // ---- Loads ----------------------------------------------------------
      INSN_LB:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_B; end
      INSN_LH:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_H; end
      INSN_LW:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_W; end
      INSN_LBU: begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_B; mem_unsigned = 1'b1; end
      INSN_LHU: begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_H; mem_unsigned = 1'b1; end

      // ---- Stores ---------------------------------------------------------
      INSN_SB:  begin alu_src_imm = 1'b1; imm_sel = IMM_S; mem_write = 1'b1; mem_size = SZ_B; end
      INSN_SH:  begin alu_src_imm = 1'b1; imm_sel = IMM_S; mem_write = 1'b1; mem_size = SZ_H; end
      INSN_SW:  begin alu_src_imm = 1'b1; imm_sel = IMM_S; mem_write = 1'b1; mem_size = SZ_W; end

      // ---- Branches -------------------------------------------------------
      INSN_BEQ:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SUB;  br_use_zero = 1'b1; end
      INSN_BNE:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SUB;  br_use_zero = 1'b1; br_invert = 1'b1; end
      INSN_BLT:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLT;  end
      INSN_BGE:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLT;  br_invert = 1'b1; end
      INSN_BLTU: begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLTU; end
      INSN_BGEU: begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLTU; br_invert = 1'b1; end

      // ---- Jumps ----------------------------------------------------------
      INSN_JAL:  begin reg_write = 1'b1; imm_sel = IMM_J; wb_sel = WB_PC4; jump = 1'b1; end
      INSN_JALR: begin reg_write = 1'b1; alu_src_imm = 1'b1; wb_sel = WB_PC4; jalr = 1'b1; end

      default: begin
        // INSN_ILLEGAL (and any undefined enum value): keep the safe defaults.
      end
    endcase
  end

endmodule

`default_nettype wire
