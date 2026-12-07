//-----------------------------------------------------------------------------
// File        : axis_if.sv
// Description : AXI4-Stream interface (TDATA/TVALID/TREADY/TLAST) with
//               clocking blocks for source driver, sink driver and monitor.
//-----------------------------------------------------------------------------
interface axis_if #(parameter int DW = 8) (input logic clk, input logic rst_n);

  logic          tvalid;
  logic          tready;
  logic [DW-1:0] tdata;
  logic          tlast;

  // Source (TB drives data into the DUT slave port)
  clocking src_cb @(posedge clk);
    default input #1step output #1;
    output tvalid, tdata, tlast;
    input  tready;
  endclocking

  // Sink (TB drives TREADY on the DUT master port)
  clocking sink_cb @(posedge clk);
    default input #1step output #1;
    output tready;
    input  tvalid, tdata, tlast;
  endclocking

  // Passive monitor
  clocking mon_cb @(posedge clk);
    default input #1step;
    input tvalid, tready, tdata, tlast;
  endclocking

  modport src_mp  (clocking src_cb,  input clk, rst_n);
  modport sink_mp (clocking sink_cb, input clk, rst_n);
  modport mon_mp  (clocking mon_cb,  input clk, rst_n);

endinterface : axis_if
