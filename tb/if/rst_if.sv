//-----------------------------------------------------------------------------
// File        : rst_if.sv
// Description : Reset control interface. Lets the environment apply a reset
//               in the middle of a test (RST-01), not only at time 0.
//-----------------------------------------------------------------------------
interface rst_if (input logic clk);

  logic rst_n;

  // Assert the active-low reset for n clock cycles, release on a clock edge
  task automatic pulse(int unsigned n = 5);
    @(posedge clk);
    rst_n <= 1'b0;
    repeat (n) @(posedge clk);
    rst_n <= 1'b1;
  endtask

endinterface : rst_if
