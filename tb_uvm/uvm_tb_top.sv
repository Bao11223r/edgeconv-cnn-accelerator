//-----------------------------------------------------------------------------
// File        : uvm_tb_top.sv
// Description : UVM testbench top. Same DUT, interfaces and bound SVA as the
//               class testbench; the test is chosen with +UVM_TESTNAME.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps

module uvm_tb_top;
  import uvm_pkg::*;
  import cnn_uvm_pkg::*;

  logic clk = 1'b0;
  logic rst_n;
  always #5 clk = ~clk;                    // 100 MHz

  rst_if       rst    (.clk(clk));
  assign rst_n = rst.rst_n;
  apb_if       apb    (.clk(clk), .rst_n(rst_n));
  axis_if #(8) s_axis (.clk(clk), .rst_n(rst_n));
  axis_if #(8) m_axis (.clk(clk), .rst_n(rst_n));

  initial begin
    rst.rst_n = 1'b0;
    repeat (10) @(posedge clk);
    rst.rst_n <= 1'b1;
  end

  cnn_acc_top #(.MAX_W(128), .FIFO_DEPTH(16)) dut (
    .clk(clk), .rst_n(rst_n),
    .psel(apb.psel), .penable(apb.penable), .pwrite(apb.pwrite), .paddr(apb.paddr),
    .pwdata(apb.pwdata), .prdata(apb.prdata), .pready(apb.pready), .pslverr(apb.pslverr),
    .s_axis_tvalid(s_axis.tvalid), .s_axis_tready(s_axis.tready),
    .s_axis_tdata(s_axis.tdata),   .s_axis_tlast(s_axis.tlast),
    .m_axis_tvalid(m_axis.tvalid), .m_axis_tready(m_axis.tready),
    .m_axis_tdata(m_axis.tdata),   .m_axis_tlast(m_axis.tlast),
    .irq(apb.irq)
  );

  bind cnn_acc_top cnn_acc_sva #(.FIFO_DEPTH(FIFO_DEPTH)) u_sva (.*);

  initial begin
    uvm_config_db #(virtual apb_if)::set(null, "*", "apb_vif", apb);
    uvm_config_db #(virtual axis_if #(8))::set(null, "*", "s_vif", s_axis);
    uvm_config_db #(virtual axis_if #(8))::set(null, "*", "m_vif", m_axis);
    uvm_config_db #(virtual rst_if)::set(null, "*", "rst_vif", rst);
    run_test("cnn_uvm_smoke_test");
  end
endmodule : uvm_tb_top
