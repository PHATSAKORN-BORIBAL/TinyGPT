// -----------------------------------------------------------------------------
// cpu_top.sv  -  TinyRV32X: single-cycle CPU, RV32I (minus FENCE / ECALL / EBREAK /
//                CSR) plus the M extension, 45 instructions in total
//
// One instruction per clock cycle (CPI = 1), Harvard architecture:
//   instruction memory : byte address 0 upward (read-only, fetch only)
//   data memory        : DMEM_BASE upward (RAM, loads and stores)
//   I/O block          : IO_BASE, aligned word stores only (output port, see below)
//
//   fetch  : instruction_memory[pc]
//   decode : decoder, control_unit, immediate_generator, register_file reads
//   execute: alu (also the branch condition and the load/store/JALR address), muldiv
//   memory : memory_map (decode + checks) and data_memory
//   write  : writeback mux -> register_file at the clock edge
//   next PC: program_counter (pc+4, or the branch / JAL / JALR target)
//
// Traps. There are no CSRs or exception vectors. If the current instruction
//   - is not one of the 45 implemented instructions            (ILLEGAL_INSN)
//   - redirects the PC to an address that is not 4-byte aligned (FETCH_MISALIGNED)
//   - is a load/store whose address is not aligned to its size  (DATA_MISALIGNED)
//   - is a load/store to an address with no memory, or an access type the target
//     does not support                                          (DATA_OUT_OF_RANGE)
// then it has NO architectural effect (no register write, no memory write, no PC
// update, no I/O), `halted` is set permanently and `trap_cause` records why. `pc`
// keeps pointing at the faulting instruction. Only `rst` clears the halt.
//
// Reset is synchronous and active-high: PC <= RESET_PC, all registers <= 0,
// halted <= 0, trap_cause <= TRAP_NONE, and a store in the reset cycle is
// suppressed. Memory contents are not cleared by reset.
//
// I/O port: while a legal word store to IO_BASE+offset commits, `io_valid` is high
// with io_addr = the store address and io_wdata = the stored value. A testbench
// samples it at the clock edge (PUTCHAR at +0, EXIT at +4).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module cpu_top
  import tinyrv32x_pkg::*;
#(
  parameter int          IMEM_WORDS = 4096,                // instruction memory depth (power of two)
  parameter int          DMEM_WORDS = 16384,               // data memory depth (power of two)
  parameter              IMEM_INIT  = "",                  // $readmemh file for the program ("" = all zero)
  parameter              DMEM_INIT  = "",                  // $readmemh file for initial data   ("" = all zero)
  parameter logic [31:0] RESET_PC   = 32'h0000_0000,
  parameter logic [31:0] DMEM_BASE  = 32'h1000_0000,
  parameter logic [31:0] IO_BASE    = 32'h2000_0000
) (
  input  logic         clk,
  input  logic         rst,

  // Observation outputs (debug / testbench).
  output logic [31:0]  pc,
  output logic [31:0]  instr,
  output logic         halted,
  output trap_cause_e  trap_cause,

  // I/O port (output only)
  output logic         io_valid,
  output logic [31:0]  io_addr,
  output logic [31:0]  io_wdata
);

  // ---------------------------------------------------------------------------
  // Signals
  // ---------------------------------------------------------------------------
  logic [6:0]  opcode;
  logic [4:0]  rd, rs1, rs2;
  logic [2:0]  funct3;
  logic [6:0]  funct7;
  insn_e       insn;
  logic        illegal;

  logic        reg_write, alu_src_imm, mem_read, mem_write, mem_unsigned;
  logic        branch, br_use_zero, br_invert, jump, jalr;
  alu_op_e     alu_op;
  alu_a_sel_e  alu_a_sel;
  md_op_e      md_op;
  imm_sel_e    imm_sel;
  wb_sel_e     wb_sel;
  mem_size_e   mem_size;

  logic [31:0] imm;
  logic [31:0] rs1_data, rs2_data;
  logic [31:0] alu_a, alu_b, alu_result;
  logic        alu_zero;
  logic [31:0] md_result;
  logic [31:0] dmem_rdata, load_data;
  logic        sel_dmem, io_store, dmem_misaligned, dmem_fault;
  logic [31:0] wb_data;
  logic [31:0] pc_plus4, branch_target, next_target;

  logic        br_cond, take_branch, take_target;
  logic        fetch_misaligned;
  trap_cause_e cause_now;
  logic        commit;     // current instruction may change architectural state
  logic        trap_now;   // current instruction traps this cycle

  // ---------------------------------------------------------------------------
  // Fetch
  // ---------------------------------------------------------------------------
  instruction_memory #(
    .WORDS     (IMEM_WORDS),
    .INIT_FILE (IMEM_INIT)
  ) u_imem (
    .addr  (pc),
    .instr (instr)
  );

  // ---------------------------------------------------------------------------
  // Decode / control
  // ---------------------------------------------------------------------------
  decoder u_decoder (
    .instr   (instr),
    .opcode  (opcode),
    .rd      (rd),
    .rs1     (rs1),
    .rs2     (rs2),
    .funct3  (funct3),
    .funct7  (funct7),
    .insn    (insn),
    .illegal (illegal)
  );

  control_unit u_control (
    .insn         (insn),
    .reg_write    (reg_write),
    .alu_a_sel    (alu_a_sel),
    .alu_src_imm  (alu_src_imm),
    .alu_op       (alu_op),
    .md_op        (md_op),
    .imm_sel      (imm_sel),
    .mem_read     (mem_read),
    .mem_write    (mem_write),
    .mem_size     (mem_size),
    .mem_unsigned (mem_unsigned),
    .wb_sel       (wb_sel),
    .branch       (branch),
    .br_use_zero  (br_use_zero),
    .br_invert    (br_invert),
    .jump         (jump),
    .jalr         (jalr)
  );

  immediate_generator u_immgen (
    .instr   (instr),
    .imm_sel (imm_sel),
    .imm     (imm)
  );

  register_file u_regfile (
    .clk    (clk),
    .rst    (rst),
    .we     (reg_write & commit),
    .waddr  (rd),
    .wdata  (wb_data),
    .raddr1 (rs1),
    .raddr2 (rs2),
    .rdata1 (rs1_data),
    .rdata2 (rs2_data)
  );

  // ---------------------------------------------------------------------------
  // Execute
  // ---------------------------------------------------------------------------
  always_comb begin
    case (alu_a_sel)
      A_PC:    alu_a = pc;
      A_ZERO:  alu_a = 32'd0;
      default: alu_a = rs1_data;
    endcase
  end

  assign alu_b = alu_src_imm ? imm : rs2_data;

  alu u_alu (
    .a      (alu_a),
    .b      (alu_b),
    .op     (alu_op),
    .result (alu_result),
    .zero   (alu_zero)
  );

  muldiv u_muldiv (
    .en     (wb_sel == WB_MD),
    .a      (rs1_data),
    .b      (rs2_data),
    .op     (md_op),
    .result (md_result)
  );

  // ---------------------------------------------------------------------------
  // Memory. The write enable depends only on the instruction and the address (not
  // on the trap logic, which would be a combinational loop through the fault
  // flags) and is gated by `halted` and `rst`: a store executing in a reset cycle
  // or after a trap must not happen. Faulting stores never reach the RAM because
  // sel_dmem is only used when the access is legal (dmem_misaligned == 0).
  // ---------------------------------------------------------------------------
  memory_map #(
    .DMEM_WORDS (DMEM_WORDS),
    .DMEM_BASE  (DMEM_BASE),
    .IO_BASE    (IO_BASE)
  ) u_mmap (
    .addr         (alu_result),
    .size         (mem_size),
    .is_load      (mem_read),
    .is_store     (mem_write),
    .sel_dmem     (sel_dmem),
    .io_store     (io_store),
    .misaligned   (dmem_misaligned),
    .access_fault (dmem_fault)
  );

  data_memory #(
    .WORDS     (DMEM_WORDS),
    .INIT_FILE (DMEM_INIT)
  ) u_dmem (
    .clk         (clk),
    .addr        (alu_result),
    .size        (mem_size),
    .is_unsigned (mem_unsigned),
    .wdata       (rs2_data),
    .we          (mem_write & sel_dmem & ~dmem_misaligned & ~halted & ~rst),
    .rdata       (dmem_rdata)
  );

  assign load_data = (mem_read & sel_dmem & ~dmem_misaligned) ? dmem_rdata : 32'd0;

  assign io_valid = io_store & ~halted & ~rst;
  assign io_addr  = alu_result;
  assign io_wdata = rs2_data;

  // ---------------------------------------------------------------------------
  // Write-back
  // ---------------------------------------------------------------------------
  writeback u_writeback (
    .wb_sel     (wb_sel),
    .alu_result (alu_result),
    .mem_data   (load_data),
    .pc_plus4   (pc_plus4),
    .md_result  (md_result),
    .wb_data    (wb_data)
  );

  // ---------------------------------------------------------------------------
  // Branch decision, trap detection and PC update
  //   Branches: the ALU computes rs1 - rs2 (BEQ/BNE, condition = zero flag) or the
  //   signed / unsigned compare (BLT/BGE, BLTU/BGEU, condition = result bit 0);
  //   `br_invert` negates it.
  //   JAL / branches target pc + imm; JALR targets (rs1 + imm) with bit 0 cleared.
  // ---------------------------------------------------------------------------
  assign br_cond       = br_use_zero ? alu_zero : alu_result[0];
  assign take_branch   = branch & (br_cond ^ br_invert);
  assign take_target   = jump | jalr | take_branch;
  assign branch_target = pc + imm;
  assign next_target   = jalr ? {alu_result[31:1], 1'b0} : branch_target;
  assign fetch_misaligned = take_target & next_target[1];   // bit 0 is always 0

  always_comb begin
    cause_now = TRAP_NONE;
    if (illegal)                   cause_now = TRAP_ILLEGAL_INSN;
    else if (fetch_misaligned)     cause_now = TRAP_FETCH_MISALIGNED;
    else if (dmem_misaligned)      cause_now = TRAP_DATA_MISALIGNED;
    else if (dmem_fault)           cause_now = TRAP_DATA_OUT_OF_RANGE;
  end

  assign trap_now = ~halted & (cause_now != TRAP_NONE);
  assign commit   = ~halted & (cause_now == TRAP_NONE);

  program_counter #(
    .RESET_PC (RESET_PC)
  ) u_pc (
    .clk         (clk),
    .rst         (rst),
    .advance     (commit),
    .take_target (take_target),
    .target      (next_target),
    .pc          (pc),
    .pc_plus4    (pc_plus4)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      halted     <= 1'b0;
      trap_cause <= TRAP_NONE;
    end else if (trap_now) begin
      halted     <= 1'b1;
      trap_cause <= cause_now;
    end
  end

  // Intentionally unused: opcode / funct3 / funct7 are exposed by the decoder for
  // observation only.
  logic unused_ok;
  assign unused_ok = &{1'b0, opcode, funct3, funct7};

endmodule

`default_nettype wire
