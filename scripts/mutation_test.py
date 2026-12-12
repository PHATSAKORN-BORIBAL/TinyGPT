#!/usr/bin/env python3
"""Mutation test: show that the testbenches really detect bugs.

For every mutant, ONE deliberate bug is injected into a COPY of the repository (the working
tree is never modified).  The testbenches then run on the copy, cheapest first, and stop at the
first one that fails:

  KILLED    some testbench failed (it noticed the bug)                        -> good
  SURVIVED  every testbench passed                                            -> a gap in the tests,
            unless the mutant is listed with an equivalence reason (see EQUIVALENT below), meaning
            I argue that it cannot change what the CPU does
  INVALID   the mutated RTL did not compile                                   -> ignored

The script exits non-zero if a mutant survives that is not marked equivalent, or if a mutant I
marked equivalent is killed (then my argument was wrong).

    python3 scripts/mutation_test.py             # all mutants, 2 in parallel
    python3 scripts/mutation_test.py -j 1
    python3 scripts/mutation_test.py -k muldiv   # only ids / descriptions that contain "muldiv" (a,b = either)
    python3 scripts/mutation_test.py --check     # only check that every pattern occurs exactly once
    python3 scripts/mutation_test.py --no-gpt    # do not run the slow GPT testbench on survivors

Survivors of all the fast testbenches are also run against the GPT program (tb_gpt, about a
minute and a half), so "KILLED by tb_gpt" means only the end-to-end program noticed the bug.
Needs the same tools as `make test` (iverilog, vvp, make, python3, the RISC-V gcc for the GPT build).
"""

import argparse
import concurrent.futures
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SNAPSHOT = None
IGNORE = shutil.ignore_patterns("build", ".git", "__pycache__", "*.zip", "*.vvp", "*.out")

# Cheapest first.  tb_gpt is the slow end-to-end run and is only used on survivors.
FAST_ORDER = ["tb_alu", "tb_muldiv", "tb_immediate_generator", "tb_control_unit", "tb_memory",
              "tb_instruction_memory", "tb_register_file", "tb_decoder", "tb_reset", "tb_directed", "tb_rand"]
SLOW_ORDER = ["tb_gpt"]

# (id, description, [(file, old text, new text), ...], equivalence reason or None)
# Every `old` must occur exactly once in its file.
M = []


def mut(mid, desc, edits, equivalent=None):
    M.append((mid, desc, edits, equivalent))


# ---- ALU --------------------------------------------------------------------------------
A = "rtl/alu.sv"
mut("alu_sub_is_add", "SUB computes a + b", [(A, "ALU_SUB:  result = a - b;", "ALU_SUB:  result = a + b;")])
mut("alu_slt_unsigned", "SLT compares unsigned", [(A, "($signed(a) < $signed(b))", "(a < b)")])
mut("alu_sltu_signed", "SLTU compares signed", [(A, "ALU_SLTU: result = {31'd0, (a < b)};", "ALU_SLTU: result = {31'd0, ($signed(a) < $signed(b))};")])
mut("alu_xor_is_or", "XOR computes a | b", [(A, "ALU_XOR:  result = a ^ b;", "ALU_XOR:  result = a | b;")])
mut("alu_and_is_or", "AND computes a | b", [(A, "ALU_AND:  result = a & b;", "ALU_AND:  result = a | b;")])
mut("alu_or_is_xor", "OR computes a ^ b", [(A, "ALU_OR:   result = a | b;", "ALU_OR:   result = a ^ b;")])
mut("alu_sra_is_srl", "SRA shifts in zeros", [(A, "result = $unsigned($signed(a) >>> shamt);", "result = a >> shamt;")])
mut("alu_srl_is_sra", "SRL shifts in the sign", [(A, "ALU_SRL:  result = a >> shamt;", "ALU_SRL:  result = $unsigned($signed(a) >>> shamt);")])
mut("alu_sll_is_srl", "SLL shifts right", [(A, "ALU_SLL:  result = a << shamt;", "ALU_SLL:  result = a >> shamt;")])
mut("alu_shamt_4bit", "shift amount uses 4 bits", [(A, "assign shamt = b[4:0];", "assign shamt = {1'b0, b[3:0]};")])
mut("alu_zero_ignores_msb", "zero flag ignores bit 31", [(A, "assign zero = (result == 32'd0);", "assign zero = (result[30:0] == 31'd0);")])
mut("alu_undefined_op_adds", "undefined ALU op acts as ADD", [(A, "default:  result = 32'd0;", "default:  result = a + b;")])

# ---- multiplier / divider -------------------------------------------------------------------
D = "rtl/muldiv.sv"
mut("md_mulh_b_unsigned", "MULH treats rs1 as unsigned", [(D, "assign a_signed = (op == MD_MUL) | (op == MD_MULH) | (op == MD_MULHSU);", "assign a_signed = (op == MD_MUL) | (op == MD_MULHSU);")])
mut("md_mulhsu_a_unsigned", "MULHSU treats rs1 as unsigned", [(D, "assign a_signed = (op == MD_MUL) | (op == MD_MULH) | (op == MD_MULHSU);", "assign a_signed = (op == MD_MUL) | (op == MD_MULH);")])
mut("md_mulhsu_b_signed", "MULHSU treats rs2 as signed", [(D, "assign b_signed = (op == MD_MUL) | (op == MD_MULH);", "assign b_signed = (op == MD_MUL) | (op == MD_MULH) | (op == MD_MULHSU);")])
mut("md_mulh_b_unsigned2", "MULH treats rs2 as unsigned", [(D, "assign b_signed = (op == MD_MUL) | (op == MD_MULH);", "assign b_signed = (op == MD_MUL);")])
mut("md_mulh_returns_lo", "MULH returns the low half", [(D, "MD_MULH:   result = prod_hi;", "MD_MULH:   result = prod_lo;")])
mut("md_mulhu_returns_lo", "MULHU returns the low half", [(D, "MD_MULHU:  result = prod_hi;", "MD_MULHU:  result = prod_lo;")])
mut("md_mul_returns_hi", "MUL returns the high half", [(D, "MD_MUL:    result = prod_lo;", "MD_MUL:    result = prod_hi;")])
mut("md_div_by_zero_zero", "DIV x/0 = 0", [(D, "MD_DIV:    result = b_zero ? 32'hFFFF_FFFF : q_val;", "MD_DIV:    result = b_zero ? 32'd0 : q_val;")])
mut("md_divu_by_zero_zero", "DIVU x/0 = 0", [(D, "MD_DIVU:   result = b_zero ? 32'hFFFF_FFFF : uq;", "MD_DIVU:   result = b_zero ? 32'd0 : uq;")])
mut("md_rem_by_zero_zero", "REM x%0 = 0", [(D, "MD_REM:    result = b_zero ? a : r_val;", "MD_REM:    result = b_zero ? 32'd0 : r_val;")])
mut("md_remu_by_zero_zero", "REMU x%0 = 0", [(D, "MD_REMU:   result = b_zero ? a : ur;", "MD_REMU:   result = b_zero ? 32'd0 : ur;")])
mut("md_remu_returns_quotient", "REMU returns the quotient", [(D, "MD_REMU:   result = b_zero ? a : ur;", "MD_REMU:   result = b_zero ? a : uq;")])
mut("md_quotient_sign_or", "quotient sign = a_neg | b_neg", [(D, "assign q_neg  = a_neg ^ b_neg;", "assign q_neg  = a_neg | b_neg;")])
mut("md_rem_sign_of_divisor", "remainder takes the sign of the divisor", [(D, "assign r_val  = a_neg ? (32'd0 - ur) : ur;", "assign r_val  = b_neg ? (32'd0 - ur) : ur;")])
mut("md_rem_not_signed", "REM treated as unsigned", [(D, "assign div_signed = (op == MD_DIV) | (op == MD_REM);", "assign div_signed = (op == MD_DIV);")])
mut("md_div_not_signed", "DIV treated as unsigned", [(D, "assign div_signed = (op == MD_DIV) | (op == MD_REM);", "assign div_signed = (op == MD_REM);")])
mut("md_abs_b_missing", "|divisor| not taken", [(D, "assign abs_b  = b_neg ? (32'd0 - b) : b;", "assign abs_b  = b;")])
mut("md_abs_a_missing", "|dividend| not taken", [(D, "assign abs_a  = a_neg ? (32'd0 - a) : a;", "assign abs_a  = a;")])
mut("md_b_zero_check_16bit", "divide-by-zero detected on the low 16 bits only", [(D, "assign b_zero = (b == 32'd0);", "assign b_zero = (b[15:0] == 16'd0);")])
mut("md_enable_ignored", "result not forced to 0 when en = 0", [(D, "    if (en) begin", "    if (1'b1) begin")])
mut("md_default_op", "undefined op code", [(D, "default:   result = 32'd0;", "default:   result = a;")], equivalent="md_op_e covers all 8 values of the 3-bit op, so the default branch cannot be reached")

# ---- register file --------------------------------------------------------------------------
R = "rtl/register_file.sv"
mut("rf_x0_writable", "x0 can be written and read back",
    [(R, "(raddr1 == 5'd0) ? 32'd0 : regs[raddr1]", "regs[raddr1]"),
     (R, "(raddr2 == 5'd0) ? 32'd0 : regs[raddr2]", "regs[raddr2]"),
     (R, "else if (we && (waddr != 5'd0))", "else if (we)")])
mut("rf_x0_stored", "writes to x0 are stored (reads still masked)", [(R, "else if (we && (waddr != 5'd0))", "else if (we)")])
mut("rf_reset_keeps_values", "reset does not clear the registers", [(R, "for (int i = 0; i < 32; i++) regs[i] <= 32'd0;", "regs[0] <= 32'd0;")])
mut("rf_ignores_write_enable", "write enable ignored", [(R, "else if (we && (waddr != 5'd0))", "else if (waddr != 5'd0)")])
mut("rf_port2_reads_port1", "read port 2 uses address 1", [(R, "(raddr2 == 5'd0) ? 32'd0 : regs[raddr2]", "(raddr2 == 5'd0) ? 32'd0 : regs[raddr1]")])
mut("rf_write_address_off_by_one", "write address + 1", [(R, "regs[waddr] <= wdata;", "regs[waddr + 5'd1] <= wdata;")])

# ---- immediate generator --------------------------------------------------------------------
G = "rtl/immediate_generator.sv"
mut("imm_i_no_signext", "I immediate not sign-extended", [(G, "assign imm_i = {{20{instr[31]}}, instr[31:20]};", "assign imm_i = {20'd0, instr[31:20]};")])
mut("imm_s_low_bits_wrong", "S immediate low bits taken from the rs2 field", [(G, "instr[31:25], instr[11:7]};", "instr[31:25], instr[24:20]};")])
mut("imm_b_bit11_wrong", "B immediate bit 11 taken from instr[20]", [(G, "instr[31], instr[7], instr[30:25]", "instr[31], instr[20], instr[30:25]")])
mut("imm_b_no_signext", "B immediate not sign-extended", [(G, "assign imm_b = {{19{instr[31]}}, instr[31]", "assign imm_b = {{19{1'b0}}, instr[31]")])
mut("imm_b_bit0_set", "B immediate bit 0 not forced to 0", [(G, "instr[11:8], 1'b0};", "instr[11:8], instr[0]};")])
mut("imm_j_bit11_wrong", "J immediate bit 11 taken from instr[7]", [(G, "instr[19:12], instr[20], instr[30:21]", "instr[19:12], instr[7], instr[30:21]")])
mut("imm_j_bit0_set", "J immediate bit 0 not forced to 0", [(G, "instr[20], instr[30:21], 1'b0};", "instr[20], instr[30:21], instr[0]};")])
mut("imm_u_shifted_wrong", "U immediate not shifted left by 12", [(G, "assign imm_u = {instr[31:12], 12'd0};", "assign imm_u = {12'd0, instr[31:12]};")])
mut("imm_undefined_select", "undefined imm_sel gives the I immediate", [(G, "default: imm = 32'd0;", "default: imm = imm_i;")])

# ---- decoder --------------------------------------------------------------------------------
C = "rtl/decoder.sv"
mut("dec_ignores_funct7_msb", "R-type decode ignores funct7[6]", [(C, "case ({funct7, funct3})", "case ({funct7 & 7'h3F, funct3})")])
mut("dec_slli_funct7_unchecked", "SLLI accepted with any funct7", [(C, "3'b001: if (funct7 == 7'b0000000) insn = INSN_SLLI;", "3'b001: insn = INSN_SLLI;")])
mut("dec_srai_funct7_unchecked", "any other funct7 accepted as SRAI", [(C, "else if (funct7 == 7'b0100000) insn = INSN_SRAI;", "else insn = INSN_SRAI;")])
mut("dec_srli_funct7_unchecked", "SRLI accepted with any funct7", [(C, "if      (funct7 == 7'b0000000) insn = INSN_SRLI;", "if      (1'b1) insn = INSN_SRLI;")])
mut("dec_jalr_funct3_unchecked", "JALR accepted with any funct3", [(C, "OPC_JALR:  if (funct3 == 3'b000) insn = INSN_JALR;", "OPC_JALR:  insn = INSN_JALR;")])
mut("dec_mul_is_mulh", "MUL decoded as MULH", [(C, "{7'b0000001, 3'b000}: insn = INSN_MUL;", "{7'b0000001, 3'b000}: insn = INSN_MULH;")])
mut("dec_divu_is_div", "DIVU decoded as DIV", [(C, "{7'b0000001, 3'b101}: insn = INSN_DIVU;", "{7'b0000001, 3'b101}: insn = INSN_DIV;")])
mut("dec_remu_is_rem", "REMU decoded as REM", [(C, "{7'b0000001, 3'b111}: insn = INSN_REMU;", "{7'b0000001, 3'b111}: insn = INSN_REM;")])
mut("dec_sub_is_add", "SUB decoded as ADD", [(C, "{7'b0100000, 3'b000}: insn = INSN_SUB;", "{7'b0100000, 3'b000}: insn = INSN_ADD;")])
mut("dec_sra_missing", "SRA not decoded", [(C, "{7'b0100000, 3'b101}: insn = INSN_SRA;", "{7'b0100000, 3'b101}: insn = INSN_ILLEGAL;")])
mut("dec_lbu_is_lb", "LBU decoded as LB", [(C, "3'b100:  insn = INSN_LBU;", "3'b100:  insn = INSN_LB;")])
mut("dec_lhu_is_lh", "LHU decoded as LH", [(C, "3'b101:  insn = INSN_LHU;", "3'b101:  insn = INSN_LH;")])
mut("dec_bltu_is_blt", "BLTU decoded as BLT", [(C, "3'b110:  insn = INSN_BLTU;", "3'b110:  insn = INSN_BLT;")])
mut("dec_bgeu_is_bge", "BGEU decoded as BGE", [(C, "3'b111:  insn = INSN_BGEU;", "3'b111:  insn = INSN_BGE;")])
mut("dec_sh_missing", "SH not decoded", [(C, "3'b001:  insn = INSN_SH;", "3'b001:  insn = INSN_ILLEGAL;")])
mut("dec_sltiu_is_slti", "SLTIU decoded as SLTI", [(C, "3'b011: insn = INSN_SLTIU;", "3'b011: insn = INSN_SLTI;")])
mut("dec_lui_is_auipc", "LUI decoded as AUIPC", [(C, "OPC_LUI:   insn = INSN_LUI;", "OPC_LUI:   insn = INSN_AUIPC;")])
mut("dec_rs2_field_shifted", "rs2 field from instr[23:19]", [(C, "assign rs2    = instr[24:20];", "assign rs2    = instr[23:19];")])
mut("dec_rd_field_shifted", "rd field from instr[10:6]", [(C, "assign rd     = instr[11:7];", "assign rd     = instr[10:6];")])
mut("dec_rs1_field_shifted", "rs1 field from instr[18:14]", [(C, "assign rs1    = instr[19:15];", "assign rs1    = instr[18:14];")])

# ---- control unit ---------------------------------------------------------------------------
U = "rtl/control_unit.sv"
mut("ctl_beq_inverted", "BEQ branches when different", [(U, "INSN_BEQ:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SUB;  br_use_zero = 1'b1; end", "INSN_BEQ:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SUB;  br_use_zero = 1'b1; br_invert = 1'b1; end")])
mut("ctl_bne_not_inverted", "BNE branches when equal", [(U, "br_use_zero = 1'b1; br_invert = 1'b1; end", "br_use_zero = 1'b1; end")])
mut("ctl_blt_unsigned", "BLT compares unsigned", [(U, "INSN_BLT:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLT;  end", "INSN_BLT:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLTU; end")])
mut("ctl_bge_not_inverted", "BGE behaves like BLT", [(U, "INSN_BGE:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLT;  br_invert = 1'b1; end", "INSN_BGE:  begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLT;  end")])
mut("ctl_bltu_signed", "BLTU compares signed", [(U, "INSN_BLTU: begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLTU; end", "INSN_BLTU: begin imm_sel = IMM_B; branch = 1'b1; alu_op = ALU_SLT;  end")])
mut("ctl_bgeu_signed", "BGEU compares signed", [(U, "alu_op = ALU_SLTU; br_invert = 1'b1; end", "alu_op = ALU_SLT;  br_invert = 1'b1; end")])
mut("ctl_lw_writes_alu", "LW writes the address instead of the data", [(U, "INSN_LW:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_W; end", "INSN_LW:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_ALU; mem_size = SZ_W; end")])
mut("ctl_lb_zero_extends", "LB zero-extends", [(U, "INSN_LB:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_B; end", "INSN_LB:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_B; mem_unsigned = 1'b1; end")])
mut("ctl_lbu_sign_extends", "LBU sign-extends", [(U, "mem_size = SZ_B; mem_unsigned = 1'b1; end", "mem_size = SZ_B; end")])
mut("ctl_lhu_sign_extends", "LHU sign-extends", [(U, "mem_size = SZ_H; mem_unsigned = 1'b1; end", "mem_size = SZ_H; end")])
mut("ctl_lh_is_word", "LH loads a word", [(U, "INSN_LH:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_H; end", "INSN_LH:  begin reg_write = 1'b1; alu_src_imm = 1'b1; mem_read = 1'b1; wb_sel = WB_MEM; mem_size = SZ_W; end")])
mut("ctl_sb_is_word", "SB stores a word", [(U, "INSN_SB:  begin alu_src_imm = 1'b1; imm_sel = IMM_S; mem_write = 1'b1; mem_size = SZ_B; end", "INSN_SB:  begin alu_src_imm = 1'b1; imm_sel = IMM_S; mem_write = 1'b1; mem_size = SZ_W; end")])
mut("ctl_sh_is_byte", "SH stores a byte", [(U, "INSN_SH:  begin alu_src_imm = 1'b1; imm_sel = IMM_S; mem_write = 1'b1; mem_size = SZ_H; end", "INSN_SH:  begin alu_src_imm = 1'b1; imm_sel = IMM_S; mem_write = 1'b1; mem_size = SZ_B; end")])
mut("ctl_sw_uses_i_imm", "SW uses the I immediate", [(U, "INSN_SW:  begin alu_src_imm = 1'b1; imm_sel = IMM_S;", "INSN_SW:  begin alu_src_imm = 1'b1; imm_sel = IMM_I;")])
mut("ctl_jal_links_alu", "JAL links the ALU result instead of PC+4", [(U, "wb_sel = WB_PC4; jump = 1'b1; end", "wb_sel = WB_ALU; jump = 1'b1; end")])
mut("ctl_jalr_no_link", "JALR does not write rd", [(U, "INSN_JALR: begin reg_write = 1'b1;", "INSN_JALR: begin reg_write = 1'b0;")])
mut("ctl_jalr_uses_rs2", "JALR adds rs2 instead of the immediate", [(U, "alu_src_imm = 1'b1; wb_sel = WB_PC4; jalr = 1'b1; end", "alu_src_imm = 1'b0; wb_sel = WB_PC4; jalr = 1'b1; end")])
mut("ctl_lui_adds_rs1", "LUI adds rs1", [(U, "alu_a_sel = A_ZERO;", "alu_a_sel = A_RS1;")])
mut("ctl_auipc_without_pc", "AUIPC does not add the PC", [(U, "alu_a_sel = A_PC;", "alu_a_sel = A_ZERO;")])
mut("ctl_slti_uses_rs2", "SLTI uses rs2 instead of the immediate", [(U, "INSN_SLTI:  begin reg_write = 1'b1; alu_src_imm = 1'b1;", "INSN_SLTI:  begin reg_write = 1'b1; alu_src_imm = 1'b0;")])
mut("ctl_srai_is_srli", "SRAI shifts logically", [(U, "INSN_SRAI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_SRA;  end", "INSN_SRAI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_SRL;  end")])
mut("ctl_sub_is_add", "SUB adds", [(U, "INSN_SUB:  begin reg_write = 1'b1; alu_op = ALU_SUB;  end", "INSN_SUB:  begin reg_write = 1'b1; alu_op = ALU_ADD;  end")])
mut("ctl_xori_is_ori", "XORI ORs", [(U, "INSN_XORI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_XOR;  end", "INSN_XORI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_OR;   end")])
mut("ctl_mulhsu_is_mulhu", "MULHSU selects the MULHU operation", [(U, "md_op = MD_MULHSU;", "md_op = MD_MULHU;")])
mut("ctl_remu_is_rem", "REMU selects the REM operation", [(U, "md_op = MD_REMU;", "md_op = MD_REM;")])
mut("ctl_mul_writes_alu", "MUL writes the ALU result", [(U, "INSN_MUL:    begin reg_write = 1'b1; wb_sel = WB_MD; md_op = MD_MUL;    end", "INSN_MUL:    begin reg_write = 1'b1; wb_sel = WB_ALU; md_op = MD_MUL;    end")])
mut("ctl_default_reg_write", "default controls write a register", [(U, "reg_write    = 1'b0;\n    alu_a_sel    = A_RS1;", "reg_write    = 1'b1;\n    alu_a_sel    = A_RS1;")])

# ---- program counter ------------------------------------------------------------------------
P = "rtl/program_counter.sv"
mut("pc_plus4_is_plus8", "sequential PC step is 8", [(P, "assign pc_plus4 = pc + 32'd4;", "assign pc_plus4 = pc + 32'd8;")])
mut("pc_reset_value", "reset loads PC = 4", [(P, "if (rst)          pc <= RESET_PC;", "if (rst)          pc <= 32'd4;")],
    equivalent=None)
mut("pc_advances_when_halted", "PC advances even when the CPU traps", [(P, "else if (advance) pc <= take_target ? target : pc_plus4;", "else pc <= take_target ? target : pc_plus4;")])
mut("pc_ignores_target", "PC never jumps", [(P, "pc <= take_target ? target : pc_plus4;", "pc <= pc_plus4;")])

# ---- top level ------------------------------------------------------------------------------
T = "rtl/cpu_top.sv"
mut("top_branch_cond_swapped", "branch condition source swapped", [(T, "assign br_cond       = br_use_zero ? alu_zero : alu_result[0];", "assign br_cond       = br_use_zero ? alu_result[0] : alu_zero;")])
mut("top_invert_ignored", "br_invert ignored", [(T, "assign take_branch   = branch & (br_cond ^ br_invert);", "assign take_branch   = branch & br_cond;")])
mut("top_branch_always_taken", "every branch is taken", [(T, "assign take_branch   = branch & (br_cond ^ br_invert);", "assign take_branch   = branch;")])
mut("top_jalr_bit0_kept", "JALR does not clear bit 0 of the target", [(T, "{alu_result[31:1], 1'b0}", "alu_result")])
mut("top_jalr_target_swapped", "JALR / branch target mux swapped", [(T, "assign next_target   = jalr ? {alu_result[31:1], 1'b0} : branch_target;", "assign next_target   = jalr ? branch_target : {alu_result[31:1], 1'b0};")])
mut("top_target_from_pc4", "branch / JAL target relative to PC+4", [(T, "assign branch_target = pc + imm;", "assign branch_target = pc_plus4 + imm;")])
mut("top_misaligned_if_not_taken", "a not-taken branch with a misaligned offset traps", [(T, "assign fetch_misaligned = take_target & next_target[1];", "assign fetch_misaligned = next_target[1];")])
mut("top_misaligned_only_jal", "only JAL traps on a misaligned target", [(T, "assign fetch_misaligned = take_target & next_target[1];", "assign fetch_misaligned = jump & next_target[1];")])
mut("top_misaligned_no_jalr", "JALR does not trap on a misaligned target", [(T, "assign fetch_misaligned = take_target & next_target[1];", "assign fetch_misaligned = (jump | take_branch) & next_target[1];")])
mut("top_fault_beats_misaligned", "access fault reported before data misalignment",
    [("rtl/memory_map.sv", "assign access_fault = access & ~bad_align & ~(in_dmem | io_ok);", "assign access_fault = access & ~(in_dmem | io_ok);"),
     (T, "else if (dmem_misaligned)      cause_now = TRAP_DATA_MISALIGNED;\n    else if (dmem_fault)           cause_now = TRAP_DATA_OUT_OF_RANGE;",
         "else if (dmem_fault)           cause_now = TRAP_DATA_OUT_OF_RANGE;\n    else if (dmem_misaligned)      cause_now = TRAP_DATA_MISALIGNED;")])
mut("top_priority_swapped_misaligned_fault", "misaligned / fault priority swapped (map still exclusive)",
    [(T, "else if (dmem_misaligned)      cause_now = TRAP_DATA_MISALIGNED;\n    else if (dmem_fault)           cause_now = TRAP_DATA_OUT_OF_RANGE;",
         "else if (dmem_fault)           cause_now = TRAP_DATA_OUT_OF_RANGE;\n    else if (dmem_misaligned)      cause_now = TRAP_DATA_MISALIGNED;")],
    equivalent="memory_map already makes misaligned and access_fault mutually exclusive (access_fault contains ~bad_align), so their order cannot matter")
mut("top_priority_illegal_last", "fetch misalignment checked before illegal",
    [(T, "if (illegal)                   cause_now = TRAP_ILLEGAL_INSN;\n    else if (fetch_misaligned)     cause_now = TRAP_FETCH_MISALIGNED;",
         "if (fetch_misaligned)          cause_now = TRAP_FETCH_MISALIGNED;\n    else if (illegal)              cause_now = TRAP_ILLEGAL_INSN;")],
    equivalent="an illegal instruction has all control outputs at their defaults (no jump, no branch), so take_target and fetch_misaligned are 0 whenever illegal is 1")
mut("top_trapping_insn_writes_reg", "a trapping instruction still writes its register", [(T, ".we     (reg_write & commit),", ".we     (reg_write & ~halted),")])
mut("top_dmem_we_in_reset", "a store in the reset cycle still writes memory", [(T, ".we          (mem_write & sel_dmem & ~dmem_misaligned & ~halted & ~rst),", ".we          (mem_write & sel_dmem & ~dmem_misaligned & ~halted),")])
mut("top_dmem_we_when_halted", "a store while halted still writes memory", [(T, ".we          (mem_write & sel_dmem & ~dmem_misaligned & ~halted & ~rst),", ".we          (mem_write & sel_dmem & ~dmem_misaligned & ~rst),")],
    equivalent="a store with sel_dmem & ~dmem_misaligned is a legal store and never traps, while halted the PC stays on the instruction that trapped, so that instruction is never such a store")
mut("top_dmem_we_misaligned", "a misaligned in-range store still writes memory", [(T, ".we          (mem_write & sel_dmem & ~dmem_misaligned & ~halted & ~rst),", ".we          (mem_write & sel_dmem & ~halted & ~rst),")])
mut("top_dmem_addr_is_rs1", "load/store address = rs1 (offset dropped)", [(T, ".addr        (alu_result),", ".addr        (rs1_data),")])
mut("top_dmem_wdata_rs1", "stores write rs1 instead of rs2", [(T, ".wdata       (rs2_data),", ".wdata       (rs1_data),")])
mut("top_io_addr_rs1", "I/O address = rs1", [(T, "assign io_addr  = alu_result;", "assign io_addr  = rs1_data;")])
mut("top_io_data_rs1", "I/O data = rs1", [(T, "assign io_wdata = rs2_data;", "assign io_wdata = rs1_data;")])
mut("top_io_valid_in_reset", "I/O strobe not suppressed in reset", [(T, "assign io_valid = io_store & ~halted & ~rst;", "assign io_valid = io_store & ~halted;")])
mut("top_alu_b_swapped", "ALU operand B mux inverted", [(T, "assign alu_b = alu_src_imm ? imm : rs2_data;", "assign alu_b = alu_src_imm ? rs2_data : imm;")])
mut("top_alu_a_pc_is_rs1", "AUIPC operand A is rs1", [(T, "A_PC:    alu_a = pc;", "A_PC:    alu_a = rs1_data;")])
mut("top_halt_not_set", "halted flag never set by a trap", [(T, "end else if (trap_now) begin", "end else if (trap_now && 1'b0) begin")])
mut("top_reset_keeps_halt", "reset does not clear the halted flag", [(T, "      halted     <= 1'b0;\n      trap_cause <= TRAP_NONE;\n    end else if (trap_now) begin", "      trap_cause <= TRAP_NONE;\n    end else if (trap_now) begin")])
mut("top_reset_keeps_cause", "reset does not clear trap_cause", [(T, "      halted     <= 1'b0;\n      trap_cause <= TRAP_NONE;\n    end else if (trap_now) begin", "      halted     <= 1'b0;\n    end else if (trap_now) begin")])
mut("top_commit_ignores_halt", "instructions may commit while halted", [(T, "assign commit   = ~halted & (cause_now == TRAP_NONE);", "assign commit   = (cause_now == TRAP_NONE);")],
    equivalent="while halted the PC is frozen on the instruction that trapped, so cause_now is still not TRAP_NONE and commit stays 0 anyway")
mut("top_trap_now_ignores_halt", "trap_now not gated by halted", [(T, "assign trap_now = ~halted & (cause_now != TRAP_NONE);", "assign trap_now = (cause_now != TRAP_NONE);")],
    equivalent="while halted the same instruction keeps trapping with the same cause, so re-writing halted and trap_cause changes nothing")
mut("top_load_data_not_gated", "load data not gated by the access checks", [(T, "assign load_data = (mem_read & sel_dmem & ~dmem_misaligned) ? dmem_rdata : 32'd0;", "assign load_data = dmem_rdata;")],
    equivalent="load_data only reaches a register through WB_MEM with commit, and a committing load has already passed every check")
mut("top_muldiv_always_enabled", "multiplier enable always on", [(T, ".en     (wb_sel == WB_MD),", ".en     (1'b1),")],
    equivalent="the enable only gates the operands to keep simulation fast; the result is used only when wb_sel == WB_MD")

# ---- memory map -----------------------------------------------------------------------------
X = "rtl/memory_map.sv"
mut("map_ram_range_double", "RAM range check allows twice the size", [(X, "assign in_dmem   = ((addr >> (AW + 2)) == (DMEM_BASE >> (AW + 2)));", "assign in_dmem   = ((addr >> (AW + 3)) == (DMEM_BASE >> (AW + 3)));")])
mut("map_io_range_wide", "I/O range check allows 16 bytes", [(X, "assign in_io     = ((addr >> 3) == (IO_BASE >> 3));", "assign in_io     = ((addr >> 4) == (IO_BASE >> 4));")])
mut("map_half_align_unchecked", "halfword alignment not checked", [(X, "((size == SZ_H) & addr[0])", "((size == SZ_H) & 1'b0)")])
mut("map_word_align_weak", "word alignment checks only bit 0", [(X, "(addr[1:0] != 2'b00)", "addr[0]")])
mut("map_io_accepts_bytes", "I/O accepts byte and halfword stores", [(X, "assign io_ok        = in_io & is_store & (size == SZ_W);", "assign io_ok        = in_io & is_store;")])
mut("map_io_accepts_loads", "I/O accepts loads", [(X, "assign io_ok        = in_io & is_store & (size == SZ_W);", "assign io_ok        = in_io & (size == SZ_W);")])
mut("map_io_store_ignores_align", "misaligned I/O store still strobes", [(X, "assign io_store     = io_ok & ~bad_align;", "assign io_store     = io_ok;")])
mut("map_stores_unchecked", "stores are not checked", [(X, "assign access    = is_load | is_store;", "assign access    = is_load;")])
mut("map_loads_unchecked", "loads are not checked", [(X, "assign access    = is_load | is_store;", "assign access    = is_store;")])
mut("map_sel_dmem_ignores_access", "sel_dmem high without an access", [(X, "assign sel_dmem     = access & in_dmem;", "assign sel_dmem     = in_dmem;")],
    equivalent="sel_dmem is always combined with mem_write or mem_read downstream, so it makes no difference when there is no access")
mut("map_fault_for_io_loads", "no fault for loads from the I/O block", [(X, "assign access_fault = access & ~bad_align & ~(in_dmem | io_ok);", "assign access_fault = access & ~bad_align & ~(in_dmem | in_io);")])

# ---- data memory / instruction memory -------------------------------------------------------
Y = "rtl/data_memory.sv"
mut("dmem_lane1_reads_lane2", "byte lane 1 reads lane 2", [(Y, "2'd1:    ld_b = w_b1;", "2'd1:    ld_b = w_b2;")])
mut("dmem_lane3_reads_lane0", "byte lane 3 reads lane 0", [(Y, "default: ld_b = w_b3;", "default: ld_b = w_b0;")])
mut("dmem_half_lanes_swapped", "halfword lanes swapped on load", [(Y, "ld_h = lane1 ? w_h1 : w_h0;", "ld_h = lane1 ? w_h0 : w_h1;")])
mut("dmem_byte_no_signext", "signed byte loads zero-extend", [(Y, "{{24{ld_b7}}, ld_b}", "{24'd0, ld_b}")])
mut("dmem_half_no_signext", "signed halfword loads zero-extend", [(Y, "{{16{ld_h15}}, ld_h}", "{16'd0, ld_h}")])
mut("dmem_byte_unsigned_sign", "unsigned byte loads sign-extend", [(Y, "SZ_B:    rdata = is_unsigned ? {24'd0, ld_b} : {{24{ld_b7}}, ld_b};", "SZ_B:    rdata = {{24{ld_b7}}, ld_b};")])
mut("dmem_store_byte2_wrong", "byte store to lane 2 hits lane 1", [(Y, "2'd2:    new_word = {w_b3, s_b, w_b1, w_b0};", "2'd2:    new_word = {w_b3, w_b2, s_b, w_b0};")])
mut("dmem_store_byte3_wrong", "byte store to lane 3 clears lane 2", [(Y, "default: new_word = {s_b, w_b2, w_b1, w_b0};", "default: new_word = {s_b, 8'd0, w_b1, w_b0};")])
mut("dmem_store_half_swapped", "halfword store lanes swapped", [(Y, "SZ_H:    new_word = lane1 ? {s_h, w_h0} : {w_h1, s_h};", "SZ_H:    new_word = lane1 ? {w_h1, s_h} : {s_h, w_h0};")])
mut("dmem_store_half_clears_other", "halfword store clears the other half", [(Y, "SZ_H:    new_word = lane1 ? {s_h, w_h0} : {w_h1, s_h};", "SZ_H:    new_word = lane1 ? {s_h, 16'd0} : {16'd0, s_h};")])
mut("dmem_write_without_enable", "RAM written on every clock", [(Y, "if (we) mem[widx] <= new_word;", "mem[widx] <= new_word;")])
mut("dmem_init_not_zero", "RAM not zero-initialised", [(Y, "for (int i = 0; i < WORDS; i++) mem[i] = 32'd0;", "for (int i = 0; i < WORDS; i++) mem[i] = 32'hFFFF_FFFF;")])
mut("imem_aliases", "out-of-range fetch aliases into the memory", [("rtl/instruction_memory.sv", "assign in_range = ((addr >> (AW + 2)) == 32'd0);", "assign in_range = 1'b1;")])
mut("imem_not_zero_init", "unwritten instruction words are NOPs, not zero", [("rtl/instruction_memory.sv", "for (int i = 0; i < WORDS; i++) mem[i] = 32'd0;", "for (int i = 0; i < WORDS; i++) mem[i] = 32'h0000_0013;")])

# ---- write-back -----------------------------------------------------------------------------
W = "rtl/writeback.sv"
mut("wb_pc4_is_alu", "write-back PC+4 select returns the ALU result", [(W, "WB_PC4:  wb_data = pc_plus4;", "WB_PC4:  wb_data = alu_result;")])
mut("wb_md_is_alu", "write-back M select returns the ALU result", [(W, "WB_MD:   wb_data = md_result;", "WB_MD:   wb_data = alu_result;")])
mut("wb_mem_is_alu", "write-back MEM select returns the ALU result", [(W, "WB_MEM:  wb_data = mem_data;", "WB_MEM:  wb_data = alu_result;")])


# ---------------------------------------------------------------------------------------------
def apply(tree, edits):
    for rel, old, new in edits:
        path = os.path.join(tree, rel)
        with open(path) as f:
            text = f.read()
        if text.count(old) != 1:
            raise RuntimeError("%s: pattern occurs %d times (need exactly 1): %r" % (rel, text.count(old), old[:70]))
        with open(path, "w") as f:
            f.write(text.replace(old, new))


def run(cmd, tree, timeout):
    return subprocess.run(cmd, cwd=tree, capture_output=True, text=True, timeout=timeout)


def run_tb(tree, tb):
    """Compile and run one testbench in `tree`.  Returns (state, detail); state is
    'invalid' (does not compile), 'pass' or 'fail'."""
    comp = run(["make", "-s", "build/%s.vvp" % tb], tree, 600)
    if comp.returncode != 0:
        return "invalid", (comp.stdout + comp.stderr).strip().splitlines()[-1:] or ["compile error"]
    env = dict(os.environ, VVP="vvp", BUILD="build")
    res = subprocess.run(["bash", "scripts/run_tests.sh", tb], cwd=tree, capture_output=True, text=True,
                         timeout=1800, env=env)
    return ("pass" if res.returncode == 0 else "fail"), []


def evaluate(mutant, use_gpt):
    mid, desc, edits, equivalent = mutant
    with tempfile.TemporaryDirectory() as tmp:
        tree = os.path.join(tmp, "repo")
        shutil.copytree(SNAPSHOT, tree, symlinks=True)
        try:
            apply(tree, edits)
        except RuntimeError as e:
            return mid, desc, "ERROR", str(e), equivalent
        for tb in FAST_ORDER + (SLOW_ORDER if use_gpt else []):
            try:
                state, detail = run_tb(tree, tb)
            except subprocess.TimeoutExpired:
                return mid, desc, "KILLED", tb + " (timeout)", equivalent
            if state == "invalid":
                return mid, desc, "INVALID", " ".join(detail), equivalent
            if state == "fail":
                return mid, desc, "KILLED", tb, equivalent
        return mid, desc, "SURVIVED", "", equivalent


def check_patterns():
    bad = 0
    for mid, desc, edits, equivalent in M:
        for rel, old, new in edits:
            with open(os.path.join(ROOT, rel)) as f:
                n = f.read().count(old)
            if n != 1:
                print("PATTERN ERROR %s: %s occurs %d times: %r" % (mid, rel, n, old[:70]))
                bad += 1
            if old == new:
                print("PATTERN ERROR %s: old == new" % mid)
                bad += 1
    ids = [m[0] for m in M]
    if len(ids) != len(set(ids)):
        print("duplicate mutant ids")
        bad += 1
    return bad


def main():
    global SNAPSHOT
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-j", type=int, default=2, help="mutants run in parallel (default 2)")
    ap.add_argument("-k", default="", help="only mutants whose id or description contains this text (comma-separated list allowed)")
    ap.add_argument("--check", action="store_true", help="only check that every pattern occurs exactly once")
    ap.add_argument("--no-gpt", action="store_true", help="do not run the slow GPT testbench on survivors")
    args = ap.parse_args()

    if check_patterns():
        return 2
    if args.check:
        print("mutation_test --check OK: %d mutants, every pattern occurs exactly once" % len(M))
        return 0

    keys = [k for k in args.k.split(",")]
    todo = [m for m in M if any(k in m[0] or k in m[1] for k in keys)]
    if not todo:
        print("no mutant matches -k %r" % args.k)
        return 2

    with tempfile.TemporaryDirectory() as snap_root:
        SNAPSHOT = os.path.join(snap_root, "snapshot")
        shutil.copytree(ROOT, SNAPSHOT, ignore=IGNORE, symlinks=True)
        print("preparing the test inputs in a private copy of the repository ...", flush=True)
        prep = run(["make", "-s", "vectors-ready"], SNAPSHOT, 1800)
        if prep.returncode != 0:
            print(prep.stdout + prep.stderr)
            print("cannot prepare the test inputs")
            return 2
        # the unmodified copy must pass every fast testbench, otherwise "killed" would mean nothing
        for tb in FAST_ORDER:
            state, detail = run_tb(SNAPSHOT, tb)
            if state != "pass":
                print("the UNMODIFIED design fails %s (%s): fix that before running mutation tests" % (tb, state))
                return 2
        print("unmodified design: all %d fast testbenches pass; running %d mutants ..." % (len(FAST_ORDER), len(todo)), flush=True)

        results = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.j) as pool:
            futs = [pool.submit(evaluate, m, not args.no_gpt) for m in todo]
            for fut in concurrent.futures.as_completed(futs):
                r = fut.result()
                results.append(r)
                mid, desc, state, detail, equivalent = r
                print("  %-9s %-34s %s" % (state, mid, detail), flush=True)

    order = {m[0]: i for i, m in enumerate(M)}
    results.sort(key=lambda r: order[r[0]])
    killed = [r for r in results if r[2] == "KILLED"]
    survived = [r for r in results if r[2] == "SURVIVED"]
    invalid = [r for r in results if r[2] == "INVALID"]
    errors = [r for r in results if r[2] == "ERROR"]
    unexpected = [r for r in survived if r[4] is None]
    equiv_ok = [r for r in survived if r[4] is not None]
    equiv_killed = [r for r in killed if r[4] is not None]

    by_tb = {}
    for r in killed:
        by_tb[r[3].split()[0]] = by_tb.get(r[3].split()[0], 0) + 1

    print("\n==== mutation test summary ====")
    print("mutants run            : %d" % len(results))
    print("killed                 : %d   (first failing testbench: %s)" %
          (len(killed), ", ".join("%s %d" % kv for kv in sorted(by_tb.items()))))
    print("survived, equivalent   : %d   (argued in the script to be unable to change behaviour)" % len(equiv_ok))
    print("survived, UNEXPECTED   : %d" % len(unexpected))
    print("invalid (no compile)   : %d" % len(invalid))
    for r in equiv_ok:
        print("  equivalent  %s: %s\n              reason: %s" % (r[0], r[1], r[4]))
    for r in unexpected:
        print("  SURVIVOR    %s: %s" % (r[0], r[1]))
    for r in equiv_killed:
        print("  KILLED BUT MARKED EQUIVALENT  %s: %s (killed by %s) -> the equivalence argument is wrong" % (r[0], r[1], r[3]))
    for r in invalid + errors:
        print("  %s %s: %s" % (r[2], r[0], r[3]))
    ok = not unexpected and not equiv_killed and not errors
    print("RESULT: %s" % ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
