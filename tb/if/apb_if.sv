//-----------------------------------------------------------------------------
// File        : apb_if.sv
// Description : APB3 interface + IRQ sideband, with clocking blocks for the
//               master driver and the passive monitor.
//-----------------------------------------------------------------------------
interface apb_if (input logic clk, input logic rst_n);

  logic        psel;
  logic        penable;
  logic        pwrite;
  logic [7:0]  paddr;
  logic [31:0] pwdata;
  logic [31:0] prdata;
  logic        pready;
  logic        pslverr;
  logic        irq;          // interrupt sideband from the DUT

  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    output psel, penable, pwrite, paddr, pwdata;
    input  prdata, pready, pslverr, irq;
  endclocking

  clocking mon_cb @(posedge clk);
    default input #1step;
    input psel, penable, pwrite, paddr, pwdata, prdata, pready, pslverr, irq;
  endclocking

  modport drv_mp (clocking drv_cb, input clk, rst_n, irq);
  modport mon_mp (clocking mon_cb, input clk, rst_n);

  // Bring bus to idle (used at time 0 / reset)
  task automatic init();
    psel    = 1'b0;
    penable = 1'b0;
    pwrite  = 1'b0;
    paddr   = '0;
    pwdata  = '0;
  endtask

endinterface : apb_if
