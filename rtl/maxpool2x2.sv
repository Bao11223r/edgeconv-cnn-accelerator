//-----------------------------------------------------------------------------
// File        : maxpool2x2.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : Streaming 2x2 / stride-2 max-pooling (optional, bypassable).
//   Input  : conv-output pixels in raster order with (row, col) tags.
//   Even row : at even col keep h = x ; at odd col  rowbuf[col/2] = max(h, x)
//   Odd  row : at even col keep h = x ; at odd col  y = max(rowbuf[col/2], h, x)
//   A trailing odd column / row (odd OW / OH) is dropped (floor semantics).
//   pool_en = 0 : registered pass-through.
//   Latency : 1 cycle.
//-----------------------------------------------------------------------------
module maxpool2x2
  import cnn_acc_pkg::*;
#(
  parameter int MAX_W = 128
)(
  input  logic               clk,
  input  logic               rst_n,
  input  logic               flush,
  input  logic               pool_en,
  input  logic               in_valid,
  input  logic [PIX_W-1:0]   in_pix,
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [7:0]         in_row,    // only the parity bit is used
  input  logic [7:0]         in_col,    // parity + pair index
  /* verilator lint_on UNUSEDSIGNAL */
  output logic               out_valid,
  output logic [PIX_W-1:0]   out_pix
);

  localparam int HW = MAX_W / 2;
  localparam int HA = $clog2(HW);

  logic [PIX_W-1:0] rowbuf [HW];
  logic [PIX_W-1:0] hold;            // left pixel of the current 2-pixel pair
  logic [PIX_W-1:0] pair_max, quad_max;
  logic [HA-1:0]    idx;
  logic             odd_row, odd_col;

  assign idx      = in_col[HA:1];
  assign odd_row  = in_row[0];
  assign odd_col  = in_col[0];
  assign pair_max = (hold > in_pix) ? hold : in_pix;
  assign quad_max = (rowbuf[idx] > pair_max) ? rowbuf[idx] : pair_max;

  // horizontal pair register
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)                          hold <= '0;
    else if (in_valid && !odd_col)       hold <= in_pix;
  end

  // half-width line buffer for even rows
  always_ff @(posedge clk) begin
    if (in_valid && odd_col && !odd_row) rowbuf[idx] <= pair_max;
  end

  // output
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_valid <= 1'b0;
      out_pix   <= '0;
    end else if (flush) begin
      out_valid <= 1'b0;
    end else if (!pool_en) begin
      out_valid <= in_valid;
      if (in_valid) out_pix <= in_pix;
    end else begin
      out_valid <= in_valid && odd_row && odd_col;
      if (in_valid && odd_row && odd_col) out_pix <= quad_max;
    end
  end

endmodule : maxpool2x2
