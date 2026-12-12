// -----------------------------------------------------------------------------
// tb_reset.sv  -  reset behaviour and the "nothing happens in a reset cycle" rule
//
// A six-instruction program is written straight into the instruction memory:
//     0: lui  x1, 0x20000      x1 = I/O base
//     4: lui  x3, 0x10000      x3 = RAM base
//     8: addi x2, x0, 0x41     x2 = 'A'
//    12: sw   x2, 0(x1)        PUTCHAR 'A'
//    16: sw   x2, 0(x3)        RAM[0] = 0x41
//    20: (all zeros)           illegal instruction -> trap
//
//  1. plain run: both stores happen once, the trap is recorded
//  2. reset after the trap: halted, trap_cause, pc and all registers are cleared; the RAM and
//     the instruction memory are NOT cleared
//  3. reset in the cycle of the I/O store: no io_valid strobe, no I/O event
//  4. reset in the cycle of the RAM store: the RAM is not written
//  5. reset in the cycle of the illegal instruction: the trap is not latched
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_reset;
  import tinyrv32x_pkg::*;
  `include "tb_util.svh"

  logic        clk = 1'b0;
  logic        rst = 1'b1;
  logic [31:0] pc, instr, io_addr, io_wdata;
  logic        halted, io_valid;
  trap_cause_e trap_cause;

  cpu_top #(.IMEM_WORDS(64), .DMEM_WORDS(64)) dut (
    .clk (clk), .rst (rst), .pc (pc), .instr (instr), .halted (halted), .trap_cause (trap_cause),
    .io_valid (io_valid), .io_addr (io_addr), .io_wdata (io_wdata)
  );

  always #5 clk = ~clk;

  // I/O monitor: samples the strobe just before each clock edge
  integer      io_events;
  logic [31:0] io_last_addr, io_last_data;
  always @(posedge clk) begin
    if (io_valid === 1'b1) begin
      io_events    = io_events + 1;
      io_last_addr = io_addr;
      io_last_data = io_wdata;
    end
  end

  task automatic do_reset;
    rst = 1'b1;
    repeat (2) @(posedge clk);
    #1 rst = 1'b0;
  endtask

  // run until the PC (sampled just after a clock edge) equals target
  task automatic step_to(input logic [31:0] target);
    integer guard;
    guard = 0;
    while (pc !== target && guard < 100) begin
      @(posedge clk);
      #1;
      guard = guard + 1;
    end
    check_eq($sformatf("reached pc = %0d", target), pc, target);
  endtask

  integer i;
  logic [31:0] imem3_before;

  initial begin
    tb_begin("tb_reset");
    io_events = 0;
    for (i = 0; i < 64; i = i + 1) dut.u_imem.mem[i] = 32'd0;
    for (i = 0; i < 64; i = i + 1) dut.u_dmem.mem[i] = 32'd0;
    dut.u_imem.mem[0] = 32'h200000B7;
    dut.u_imem.mem[1] = 32'h100001B7;
    dut.u_imem.mem[2] = 32'h04100113;
    dut.u_imem.mem[3] = 32'h0020A023;
    dut.u_imem.mem[4] = 32'h0021A023;
    imem3_before = dut.u_imem.mem[3];

    // ---- 1. plain run -------------------------------------------------------------
    do_reset;
    check_eq("after reset: pc", pc, 32'd0);
    check_eq("after reset: halted", {31'd0, halted}, 32'd0);
    repeat (12) @(posedge clk);
    #1;
    check_eq("run: halted at the illegal instruction", {31'd0, halted}, 32'd1);
    check_eq("run: trap cause is ILLEGAL_INSN", {29'd0, trap_cause}, 32'd1);
    check_eq("run: pc stays on the illegal instruction", pc, 32'd20);
    check_eq("run: exactly one I/O event", io_events, 32'd1);
    check_eq("run: I/O address", io_last_addr, 32'h2000_0000);
    check_eq("run: I/O data", io_last_data, 32'h0000_0041);
    check_eq("run: RAM[0] written", dut.u_dmem.mem[0], 32'h0000_0041);
    check_eq("run: x2", dut.u_regfile.regs[2], 32'h0000_0041);
    check_eq("run: x1", dut.u_regfile.regs[1], 32'h2000_0000);

    // ---- 2. reset after a trap ------------------------------------------------------
    do_reset;
    check_eq("reset after trap: halted cleared", {31'd0, halted}, 32'd0);
    check_eq("reset after trap: trap_cause cleared", {29'd0, trap_cause}, 32'd0);
    check_eq("reset after trap: pc", pc, 32'd0);
    for (i = 0; i < 32; i = i + 1)
      check_eq($sformatf("reset after trap: x%0d cleared", i), dut.u_regfile.regs[i], 32'd0);
    check_eq("reset does not clear the RAM", dut.u_dmem.mem[0], 32'h0000_0041);
    check_eq("reset does not clear the instruction memory", dut.u_imem.mem[3], imem3_before);

    // ---- 3. reset in the cycle of the I/O store ----------------------------------------
    dut.u_dmem.mem[0] = 32'd0;
    do_reset;
    io_events = 0;
    step_to(32'd12);
    #1;
    check_eq("I/O store without reset: io_valid is high", {31'd0, io_valid}, 32'd1);
    check_eq("I/O store without reset: io_addr", io_addr, 32'h2000_0000);
    check_eq("I/O store without reset: io_wdata", io_wdata, 32'h0000_0041);
    rst = 1'b1;
    #1;
    check_eq("I/O store in a reset cycle: io_valid is low", {31'd0, io_valid}, 32'd0);
    @(posedge clk);
    #1 rst = 1'b0;
    check_eq("I/O store in a reset cycle: no I/O event was seen", io_events, 32'd0);
    check_eq("I/O store in a reset cycle: pc is back at 0", pc, 32'd0);

    // ---- 4. reset in the cycle of the RAM store ------------------------------------------
    dut.u_dmem.mem[0] = 32'd0;
    do_reset;
    step_to(32'd16);
    rst = 1'b1;
    @(posedge clk);
    #1 rst = 1'b0;
    check_eq("RAM store in a reset cycle: RAM[0] not written", dut.u_dmem.mem[0], 32'd0);
    check_eq("RAM store in a reset cycle: pc is back at 0", pc, 32'd0);

    // ---- 5. reset in the cycle of the illegal instruction ------------------------------
    do_reset;
    step_to(32'd20);
    check_eq("before the trap is latched: halted is 0", {31'd0, halted}, 32'd0);
    rst = 1'b1;
    @(posedge clk);
    #1 rst = 1'b0;
    check_eq("trap in a reset cycle: halted stays 0", {31'd0, halted}, 32'd0);
    check_eq("trap in a reset cycle: trap_cause stays NONE", {29'd0, trap_cause}, 32'd0);
    check_eq("trap in a reset cycle: pc is back at 0", pc, 32'd0);

    tb_end;
  end
endmodule
