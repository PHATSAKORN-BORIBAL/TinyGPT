// -----------------------------------------------------------------------------
// tb_diff.svh  -  body of the program-level tests tb_rand and tb_directed
//
// Runs every program DIR/pK.hex on the CPU and compares the COMPLETE final state with
// the expected one in DIR/pK.exp:  x0..x31, pc, trap cause, "exited" flag, number and sum of I/O writes,
// and the first 256 words of data memory.
//
// tb_rand:     programs from scripts/gen_random_programs.py, expected state from the ISS (rv_iss.py)
// tb_directed: programs from programs/directed/*.S, expected state derived BY HAND (scripts/directed.py)
//
// Plusargs: +dir=<dir> (default build/rand)  +n=<programs> (default 300)  +verbose
//           +list=<file>  name the programs from a list (one name per line) instead of pK; +n is then ignored
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module `TB_NAME;
  `include "tb_util.svh"

  localparam int NWORDS = 32 + 5 + 256;

  logic        clk = 1'b0;
  logic        rst = 1'b1;
  logic [31:0] pc, instr, io_addr, io_wdata;
  logic        halted, io_valid;
  tinyrv32x_pkg::trap_cause_e trap_cause;

  cpu_top #(.IMEM_WORDS(4096), .DMEM_WORDS(16384)) dut (
    .clk (clk), .rst (rst), .pc (pc), .instr (instr), .halted (halted), .trap_cause (trap_cause),
    .io_valid (io_valid), .io_addr (io_addr), .io_wdata (io_wdata)
  );

  always #5 clk = ~clk;

  logic [31:0] expv [0:NWORDS-1];
  logic [31:0] gotv [0:NWORDS-1];
  string       dir, lst, pname;
  string       names [$];
  integer      fd_list, n_names;
  integer      n_prog, k, i, cyc, io_count, n_trap, n_exit;
  logic [31:0] io_sum;
  logic        done;

  function automatic string state_label(input integer j);
    if (j < 32)       return $sformatf("x%0d", j);
    else if (j == 32) return "pc";
    else if (j == 33) return "trap cause";
    else if (j == 34) return "exited";
    else if (j == 35) return "io count";
    else if (j == 36) return "io sum";
    else              return $sformatf("dmem[%0d]", j - 37);
  endfunction

  task automatic compare(input string prog);
    for (int j = 0; j < NWORDS; j++) begin
      if (gotv[j] !== expv[j])
        check_eq($sformatf("program %s, %s", prog, state_label(j)), gotv[j], expv[j]);
      else
        tb_checks = tb_checks + 1;
    end
  endtask

  initial begin
    tb_begin(`TB_NAME_STR);
    dir = `TB_DIR;
    lst = `TB_LIST;
    void'($value$plusargs("dir=%s", dir));
    if (!$value$plusargs("n=%d", n_prog)) n_prog = 300;
    n_names = 0;
    void'($value$plusargs("list=%s", lst));
    if (lst != "") begin
      fd_list = $fopen(lst, "r");
      check_true("program list file opened", fd_list != 0);
      while ($fscanf(fd_list, "%s", pname) == 1) begin
        names.push_back(pname);
        n_names = n_names + 1;
      end
      n_prog = n_names;
    end
    n_trap = 0;
    n_exit = 0;

    for (k = 0; k < n_prog; k = k + 1) begin
      for (i = 0; i < 4096; i = i + 1) dut.u_imem.mem[i] = 32'd0;
      for (i = 0; i < 256;  i = i + 1) dut.u_dmem.mem[i] = 32'd0;
      for (i = 0; i < NWORDS; i = i + 1) expv[i] = 32'hxxxx_xxxx;
      $readmemh($sformatf("%s/p%0d.hex", dir, k), dut.u_imem.mem);
      $readmemh($sformatf("%s/p%0d.exp", dir, k), expv);
      if (n_names > 0) pname = names[k];
      else             pname = $sformatf("%0d", k);
      check_true($sformatf("program %s: expected-state file is complete", pname), expv[NWORDS-1] !== 32'hxxxx_xxxx);

      rst = 1'b1;
      repeat (2) @(posedge clk);
      #1 rst = 1'b0;
      // reset must bring the CPU to a clean state even if the previous program ended in a trap
      check_eq($sformatf("program %s: halted after reset", pname), {31'd0, halted}, 32'd0);
      check_eq($sformatf("program %s: trap_cause after reset", pname), {29'd0, trap_cause}, 32'd0);
      check_eq($sformatf("program %s: pc after reset", pname), pc, 32'd0);

      io_count = 0;
      io_sum   = 32'd0;
      cyc      = 0;
      done     = 1'b0;
      while (!done && cyc < 20000) begin
        @(posedge clk);                       // values below are the ones the CPU is about to commit
        cyc = cyc + 1;
        if (io_valid) begin
          io_count = io_count + 1;
          io_sum   = io_sum + io_wdata;
          if (io_addr == 32'h2000_0004) done = 1'b1;
        end
        if (halted) done = 1'b1;
      end
      #1;
      check_true($sformatf("program %s: finished (exit or trap) within 20000 cycles", pname), done);

      for (i = 0; i < 32; i = i + 1) gotv[i] = dut.u_regfile.regs[i];
      gotv[0]  = 32'd0;                       // x0 reads as zero by construction (the array entry is never written)
      gotv[32] = pc;
      gotv[33] = {29'd0, trap_cause};          // 0 (TRAP_NONE) for programs that ended by EXIT
      gotv[34] = halted ? 32'd0 : 32'd1;
      gotv[35] = io_count;
      gotv[36] = io_sum;
      for (i = 0; i < 256; i = i + 1) gotv[37 + i] = dut.u_dmem.mem[i];
      if (halted) n_trap = n_trap + 1; else n_exit = n_exit + 1;
      compare(pname);
    end
    $display("%0d programs: %0d ended by EXIT, %0d ended in a trap", n_prog, n_exit, n_trap);
    tb_end;
  end
endmodule
