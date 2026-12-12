// -----------------------------------------------------------------------------
// tb_register_file.sv - self-checking testbench for register_file.sv
//
//  * reset clears all registers; reset beats a simultaneous write
//  * x0 always reads 0 and ignores writes (also checks the raw storage cell)
//  * every register x1..x31 can be written and read through BOTH read ports
//  * write enable low -> no write
//  * a read in the same cycle as a write returns the OLD value (no bypass)
//  * a write never disturbs any other register
//  * 5000 random operations compared against a shadow model
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_register_file;
  `include "tb_util.svh"

  logic        clk = 1'b0;
  logic        rst;
  logic        we;
  logic [4:0]  waddr, raddr1, raddr2;
  logic [31:0] wdata;
  logic [31:0] rdata1, rdata2;

  register_file dut (
    .clk(clk), .rst(rst), .we(we), .waddr(waddr), .wdata(wdata),
    .raddr1(raddr1), .raddr2(raddr2), .rdata1(rdata1), .rdata2(rdata2)
  );

  always #5 clk = ~clk;

  // Shadow model.
  logic [31:0] shadow [0:31];

  // Distinct, non-trivial pattern for each register index.
  function automatic logic [31:0] pattern(input integer idx);
    return 32'h9E37_79B9 * idx[31:0] + 32'h0000_0001;
  endfunction

  // Drive a write for one clock edge, then release the write enable.
  task automatic write_reg(input logic [4:0] a, input logic [31:0] d);
    we = 1'b1; waddr = a; wdata = d;
    @(posedge clk);
    #1;
    we = 1'b0;
  endtask

  // Read both ports and compare with expected values.
  task automatic read_check(input string what,
                            input logic [4:0] a1, input logic [31:0] e1,
                            input logic [4:0] a2, input logic [31:0] e2);
    raddr1 = a1; raddr2 = a2;
    #1;
    check_eq({what, " port1 x", $sformatf("%0d", a1)}, rdata1, e1);
    check_eq({what, " port2 x", $sformatf("%0d", a2)}, rdata2, e2);
  endtask

  task automatic do_reset;
    rst = 1'b1; we = 1'b0;
    @(posedge clk); #1;
    rst = 1'b0;
  endtask

  integer i, n;
  logic [4:0]  ra, rb, rw;
  logic [31:0] rd_val;

  initial begin
    tb_begin("tb_register_file");
    rst = 1'b0; we = 1'b0; waddr = 5'd0; wdata = 32'd0; raddr1 = 5'd0; raddr2 = 5'd0;

    // ---- reset clears everything ----------------------------------------
    do_reset();
    for (i = 0; i < 32; i = i + 1) begin
      read_check("after reset", i[4:0], 32'd0, 5'd31 - i[4:0], 32'd0);
      shadow[i] = 32'd0;
    end

    // ---- x0 ignores writes -------------------------------------------------
    write_reg(5'd0, 32'hFFFF_FFFF);
    read_check("x0 after write", 5'd0, 32'd0, 5'd0, 32'd0);
    check_eq("x0 storage cell stays 0", dut.regs[0], 32'd0);
    write_reg(5'd0, 32'h1234_5678);
    read_check("x0 after 2nd write", 5'd0, 32'd0, 5'd0, 32'd0);
    check_eq("x0 storage cell still 0", dut.regs[0], 32'd0);

    // ---- write every register, read back through both ports --------------
    for (i = 1; i < 32; i = i + 1) begin
      write_reg(i[4:0], pattern(i));
      shadow[i] = pattern(i);
    end
    for (i = 0; i < 32; i = i + 1) begin
      // port1 reads i, port2 reads 31-i: both ports see independent addresses.
      read_check("readback", i[4:0], shadow[i], 5'd31 - i[4:0], shadow[31 - i]);
    end
    // Both ports on the same register.
    read_check("same reg both ports", 5'd17, shadow[17], 5'd17, shadow[17]);

    // ---- write enable low: no write -------------------------------------
    we = 1'b0; waddr = 5'd5; wdata = 32'hBAD0_BAD0;
    @(posedge clk); #1;
    read_check("we=0 holds value", 5'd5, shadow[5], 5'd6, shadow[6]);

    // ---- read during write returns the old value ------------------------
    raddr1 = 5'd7; raddr2 = 5'd7;
    we = 1'b1; waddr = 5'd7; wdata = 32'hCAFE_F00D;
    #1;
    check_eq("read-during-write port1 (old)", rdata1, shadow[7]);
    check_eq("read-during-write port2 (old)", rdata2, shadow[7]);
    @(posedge clk); #1;
    we = 1'b0;
    shadow[7] = 32'hCAFE_F00D;
    check_eq("after edge port1 (new)", rdata1, 32'hCAFE_F00D);
    check_eq("after edge port2 (new)", rdata2, 32'hCAFE_F00D);

    // ---- a write disturbs no other register -----------------------------
    for (i = 1; i < 32; i = i + 1) begin
      write_reg(i[4:0], ~shadow[i]);
      shadow[i] = ~shadow[i];
      for (n = 0; n < 32; n = n + 1) begin
        raddr1 = n[4:0]; #1;
        check_eq($sformatf("isolation after write x%0d: x%0d", i, n), rdata1, shadow[n]);
      end
    end

    // ---- reset beats a simultaneous write; clears everything -------------
    rst = 1'b1; we = 1'b1; waddr = 5'd9; wdata = 32'hFFFF_FFFF;
    @(posedge clk); #1;
    rst = 1'b0; we = 1'b0;
    for (i = 0; i < 32; i = i + 1) begin
      read_check("after 2nd reset", i[4:0], 32'd0, i[4:0], 32'd0);
      shadow[i] = 32'd0;
    end

    // ---- random operations vs shadow model ------------------------------
    for (n = 0; n < 5000; n = n + 1) begin
      rw     = rnd32();
      rd_val = rnd32();
      ra     = rnd32();
      rb     = rnd32();
      we     = rnd32();                       // bit 0: random write enable
      waddr  = rw; wdata = rd_val; raddr1 = ra; raddr2 = rb;
      #1;
      // reads before the edge see the shadow model state
      check_eq($sformatf("random %0d port1 x%0d", n, ra), rdata1, (ra == 5'd0) ? 32'd0 : shadow[ra]);
      check_eq($sformatf("random %0d port2 x%0d", n, rb), rdata2, (rb == 5'd0) ? 32'd0 : shadow[rb]);
      @(posedge clk); #1;
      if (we && rw != 5'd0) shadow[rw] = rd_val;
      we = 1'b0;
    end
    for (i = 0; i < 32; i = i + 1) begin
      read_check("final random state", i[4:0], shadow[i], 5'd31 - i[4:0], shadow[31 - i]);
    end

    tb_end();
  end

endmodule
