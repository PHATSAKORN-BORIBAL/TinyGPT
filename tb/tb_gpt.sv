// -----------------------------------------------------------------------------
// tb_gpt.sv  -  runs the GPT demo program on the CPU and checks its output
//
// The program (sw/, built from C) prints, through the I/O PUTCHAR register, one
// line per generated name: "<name> <hash of every logit vector it computed>",
// then "DONE <hash>", and finally writes the EXIT register. The expected text comes
// from the SAME C source compiled for the host (build/gpt.expected), so every
// character -- including the 32-bit logit hashes -- is compared as it is printed.
//
// Plusargs: +verbose prints every passing check; +progress prints a line every 100k
// cycles; +trace=N prints pc and instruction for the first N cycles.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

`ifndef IMEM_HEX
`define IMEM_HEX "build/gpt.imem.hex"
`endif
`ifndef DMEM_HEX
`define DMEM_HEX "build/gpt.dmem.hex"
`endif
`ifndef EXPECTED
`define EXPECTED "build/gpt.expected"
`endif
`ifndef MAX_CYCLES
`define MAX_CYCLES 200000000
`endif

module tb_gpt;
  `include "tb_util.svh"

  logic        clk = 1'b0;
  logic        rst = 1'b1;
  logic [31:0] pc, instr, io_addr, io_wdata;
  logic        halted, io_valid;
  tinyrv32x_pkg::trap_cause_e trap_cause;

  cpu_top #(
    .IMEM_WORDS (4096),
    .DMEM_WORDS (16384),
    .IMEM_INIT  (`IMEM_HEX),
    .DMEM_INIT  (`DMEM_HEX)
  ) dut (
    .clk (clk), .rst (rst), .pc (pc), .instr (instr), .halted (halted), .trap_cause (trap_cause),
    .io_valid (io_valid), .io_addr (io_addr), .io_wdata (io_wdata)
  );

  always #5 clk = ~clk;

  integer fd_exp;
  integer exp_ch;
  integer n_chars;
  integer cycles;
  logic   finished;
  logic   progress;
  integer trace_n;

  initial begin
    tb_begin("tb_gpt");
    progress = $test$plusargs("progress");
    if (!$value$plusargs("trace=%d", trace_n)) trace_n = 0;
    n_chars  = 0;
    cycles   = 0;
    finished = 1'b0;
    fd_exp   = $fopen(`EXPECTED, "r");
    check_true("expected-output file opened", fd_exp != 0);
    repeat (3) @(posedge clk);
    #1 rst = 1'b0;
  end

  // Everything is sampled at the rising edge, i.e. before the CPU's own updates.
  always @(posedge clk) begin
    if (!rst && !finished) begin
      cycles = cycles + 1;
      if (cycles <= trace_n) $display("  cycle %0d: pc=0x%08h instr=0x%08h", cycles, pc, instr);

      if (io_valid && io_addr == 32'h2000_0000) begin
        exp_ch  = $fgetc(fd_exp);
        n_chars = n_chars + 1;
        check_eq("output character", io_wdata, exp_ch);
        $write("%c", io_wdata[7:0]);
      end

      if (io_valid && io_addr == 32'h2000_0004) begin
        finished = 1'b1;
        $display("program exited with code %0d after %0d cycles (%0d instructions retired, CPI = 1)", io_wdata, cycles, cycles);
        check_eq("exit code", io_wdata, 32'd0);
        exp_ch = $fgetc(fd_exp);
        check_eq("expected output fully consumed (EOF)", exp_ch, 32'hFFFF_FFFF);
        check_true("printed at least one character", n_chars > 0);
        check_true("CPU did not trap", !halted);
        tb_end;
      end

      if (halted) begin
        finished = 1'b1;
        $display("CPU trapped: cause %0d at pc 0x%08h (instruction 0x%08h) after %0d cycles", trap_cause, pc, instr, cycles);
        check_true("CPU did not trap", 1'b0);
        tb_end;
      end

      if (progress && (cycles % 100000 == 0)) $display("  ... %0d cycles, pc = 0x%08h", cycles, pc);

      if (cycles >= `MAX_CYCLES) begin
        finished = 1'b1;
        $display("watchdog: no EXIT after %0d cycles", cycles);
        check_true("program finished within the cycle limit", 1'b0);
        tb_end;
      end
    end
  end
endmodule
