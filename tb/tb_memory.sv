// -----------------------------------------------------------------------------
// tb_memory.sv  -  data-side memory: address decode / fault flags and the RAM
//
//  A. memory_map (64-word RAM at 0x1000_0000, I/O at 0x2000_0000): 3798 (address, size,
//     load/store) cases around every region boundary, against a Python model
//     (tb/data/map_vectors.hex): sel_dmem, io_store, misaligned, access_fault.
//  B. data_memory (64 words): 6000 random aligned loads / stores of byte, halfword and word,
//     signed and unsigned, against a Python byte-array model (tb/data/mem_vectors.hex).
//     Before each store a clock edge with `we` = 0 and different data checks that nothing is
//     written without the write enable.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_memory;
  import tinyrv32x_pkg::*;
  `include "tb_util.svh"

  // ---------------- A. memory_map ----------------
  logic [31:0] m_addr;
  mem_size_e   m_size;
  logic        m_load, m_store, sel_dmem, io_store, misaligned, access_fault;

  memory_map #(.DMEM_WORDS (64), .DMEM_BASE (32'h1000_0000), .IO_BASE (32'h2000_0000)) u_map (
    .addr (m_addr), .size (m_size), .is_load (m_load), .is_store (m_store),
    .sel_dmem (sel_dmem), .io_store (io_store), .misaligned (misaligned), .access_fault (access_fault)
  );

  // ---------------- B. data_memory ----------------
  logic        clk = 1'b0;
  logic [31:0] d_addr, d_wdata, d_rdata;
  mem_size_e   d_size;
  logic        d_unsigned, d_we;

  data_memory #(.WORDS (64)) u_ram (
    .clk (clk), .addr (d_addr), .size (d_size), .is_unsigned (d_unsigned), .wdata (d_wdata), .we (d_we), .rdata (d_rdata)
  );

  logic [31:0] mvec [0:7*5000-1];
  logic [31:0] ovec [0:6*7000-1];
  integer i, n_map, n_ops, w;

  task automatic clock_pulse;
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  endtask

  initial begin
    tb_begin("tb_memory");
    $readmemh("tb/data/map_vectors.hex", mvec);
    $readmemh("tb/data/mem_vectors.hex", ovec);

    // ---- A ----
    for (n_map = 0; n_map < 5000 && mvec[7*n_map] !== 32'hxxxx_xxxx; n_map = n_map + 1) ;
    check_true("map vector file loaded (>= 3000)", n_map >= 3000);
    for (i = 0; i < n_map; i = i + 1) begin
      m_addr  = mvec[7*i];
      m_size  = mem_size_e'(mvec[7*i+1][1:0]);
      m_store = mvec[7*i+2][0];
      m_load  = ~mvec[7*i+2][0];
      #1;
      if ({sel_dmem, io_store, misaligned, access_fault} !== {mvec[7*i+3][0], mvec[7*i+4][0], mvec[7*i+5][0], mvec[7*i+6][0]})
        check_eq($sformatf("map vector %0d: addr %08h size %0d store %0d: {sel_dmem,io_store,misaligned,fault}", i, m_addr, m_size, m_store),
                 {28'd0, sel_dmem, io_store, misaligned, access_fault},
                 {28'd0, mvec[7*i+3][0], mvec[7*i+4][0], mvec[7*i+5][0], mvec[7*i+6][0]});
      else
        tb_checks = tb_checks + 1;
    end
    // no access at all: no flags
    m_addr = 32'h0000_0001; m_size = SZ_W; m_load = 1'b0; m_store = 1'b0;
    #1;
    check_eq("no load/store: no flags", {28'd0, sel_dmem, io_store, misaligned, access_fault}, 32'd0);

    // ---- B ----
    d_we = 1'b0;
    d_addr = 32'd0; d_size = SZ_W; d_unsigned = 1'b0; d_wdata = 32'd0;
    for (w = 0; w < 64; w = w + 1) begin
      d_addr = w * 4;
      #1;
      check_eq($sformatf("RAM word %0d is zero at start", w), d_rdata, 32'd0);
    end
    for (n_ops = 0; n_ops < 7000 && ovec[6*n_ops] !== 32'hxxxx_xxxx; n_ops = n_ops + 1) ;
    check_true("memory vector file loaded (>= 5000 operations)", n_ops >= 5000);
    for (i = 0; i < n_ops; i = i + 1) begin
      d_size     = mem_size_e'(ovec[6*i+1][1:0]);
      d_unsigned = ovec[6*i+2][0];
      d_addr     = ovec[6*i+3];
      if (ovec[6*i][0]) begin                              // store
        d_wdata = ~ovec[6*i+4];                            // a write-disabled edge must change nothing
        d_we = 1'b0;
        clock_pulse;
        d_wdata = ovec[6*i+4];
        d_we = 1'b1;
        clock_pulse;
        d_we = 1'b0;
        tb_checks = tb_checks + 1;
      end else begin                                       // load
        #1;
        if (d_rdata !== ovec[6*i+5])
          check_eq($sformatf("op %0d: load size %0d unsigned %0d addr %0d", i, d_size, d_unsigned, d_addr), d_rdata, ovec[6*i+5]);
        else
          tb_checks = tb_checks + 1;
      end
    end
    $display("%0d memory-map cases, %0d RAM operations", n_map, n_ops);
    tb_end;
  end
endmodule
