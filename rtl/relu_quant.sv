//-----------------------------------------------------------------------------
// File        : relu_quant.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : ReLU + re-quantization back to 8-bit.
//     y = (acc < 0) ? 0 : min( acc >> SHIFT , 255 )
//   Latency : 1 cycle.
//-----------------------------------------------------------------------------
module relu_quant
  import cnn_acc_pkg::*;
(
  input  logic                      clk,
  input  logic                      rst_n,
  input  logic                      flush,
  input  logic [SHIFT_W-1:0]        shift,
  input  logic                      in_valid,
  input  logic signed [ACC_W-1:0]   in_acc,
  input  logic [7:0]                in_row,
  input  logic [7:0]                in_col,
  output logic                      out_valid,
  output logic [PIX_W-1:0]          out_pix,
  output logic [7:0]                out_row,
  output logic [7:0]                out_col
);

  logic [ACC_W-1:0] shifted;
  logic [PIX_W-1:0] q_pix;

  // ReLU first, so the shift is applied to a non-negative value
  assign shifted = in_acc[ACC_W-1] ? '0 : ($unsigned(in_acc) >> shift);
  assign q_pix   = (shifted > ACC_W'(255)) ? 8'hFF : shifted[PIX_W-1:0];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_valid <= 1'b0;
      out_pix   <= '0;
      out_row   <= '0;
      out_col   <= '0;
    end else begin
      out_valid <= in_valid && !flush;
      if (in_valid) begin
        out_pix <= q_pix;
        out_row <= in_row;
        out_col <= in_col;
      end
    end
  end

endmodule : relu_quant
