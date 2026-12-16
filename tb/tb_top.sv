//-----------------------------------------------------------------------------
// File        : tb_top.sv
// Description : Testbench top: clock/reset, interfaces, DUT, test launch.
//   Run options:
//     +TEST=<test_name>      select test (default test_smoke)
//     +NUM_FRAMES=<n>        frames for random/pool/back2back tests
//     +ITERS=<n>             iterations for test_reg_rw
//     +DUMP                  dump waveform (VCD) to waves.vcd
//-----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_top;

  import cnn_tb_pkg::*;
  import cnn_test_pkg::*;

  localparam int    MAX_W      = 128;
  localparam int    FIFO_DEPTH = 16;
  localparam real   CLK_PERIOD = 10.0;   // 100 MHz

  // ---------------------------------------------------------------------------
  // Clock & reset
  // ---------------------------------------------------------------------------
  logic clk   = 1'b0;
  logic rst_n;

  always #(CLK_PERIOD / 2.0) clk = ~clk;

  rst_if rst (.clk(clk));               // the env can also reset mid-test
  assign rst_n = rst.rst_n;

  initial begin
    rst.rst_n = 1'b0;
    repeat (10) @(posedge clk);
    rst.rst_n <= 1'b1;
  end

  // ---------------------------------------------------------------------------
  // Interfaces
  // ---------------------------------------------------------------------------
  apb_if          apb    (.clk(clk), .rst_n(rst_n));
  axis_if #(8)    s_axis (.clk(clk), .rst_n(rst_n));
  axis_if #(8)    m_axis (.clk(clk), .rst_n(rst_n));

  // ---------------------------------------------------------------------------
  // DUT
  // ---------------------------------------------------------------------------
  cnn_acc_top #(
    .MAX_W      (MAX_W),
    .FIFO_DEPTH (FIFO_DEPTH)
  ) dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .psel           (apb.psel),
    .penable        (apb.penable),
    .pwrite         (apb.pwrite),
    .paddr          (apb.paddr),
    .pwdata         (apb.pwdata),
    .prdata         (apb.prdata),
    .pready         (apb.pready),
    .pslverr        (apb.pslverr),
    .s_axis_tvalid  (s_axis.tvalid),
    .s_axis_tready  (s_axis.tready),
    .s_axis_tdata   (s_axis.tdata),
    .s_axis_tlast   (s_axis.tlast),
    .m_axis_tvalid  (m_axis.tvalid),
    .m_axis_tready  (m_axis.tready),
    .m_axis_tdata   (m_axis.tdata),
    .m_axis_tlast   (m_axis.tlast),
    .irq            (apb.irq)
  );

  // White-box assertions bound into every instance of the DUT
  bind cnn_acc_top cnn_acc_sva #(.FIFO_DEPTH(FIFO_DEPTH)) u_sva (.*);

  // ---------------------------------------------------------------------------
  // Test launch
  // ---------------------------------------------------------------------------
  initial begin : main
    cnn_env       env;
    cnn_base_test test;
    string        test_name;

    if (!$value$plusargs("TEST=%s", test_name)) test_name = "test_smoke";

    if ($test$plusargs("DUMP")) begin
      $dumpfile("waves.vcd");
      $dumpvars(0, tb_top);
    end

    env  = new(apb, s_axis, m_axis, rst);
    test = create_test(test_name, env);
    if (test == null) $fatal(1, "Test '%s' not found", test_name);

    test.run();
    $finish;
  end

  // Global watchdog (protects against a hung handshake)
  initial begin : watchdog
    int unsigned limit_us;
    if (!$value$plusargs("TIMEOUT_US=%d", limit_us)) limit_us = 200_000;
    #(limit_us * 1us);
    $display("[WATCHDOG] simulation exceeded %0d us -> FAIL", limit_us);
    $finish;
  end

endmodule : tb_top
