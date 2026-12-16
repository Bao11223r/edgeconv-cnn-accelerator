//-----------------------------------------------------------------------------
// File        : conv3x3_mac.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : 9-way parallel MAC with a 3-stage pipeline.
//   Stage 1 : 9 multipliers   P[i] = pix[i] (u8) * K[i] (s8)    -> s17
//   Stage 2 : row adders      S[r] = P[3r] + P[3r+1] + P[3r+2] -> s19
//   Stage 3 : final adder     ACC  = S[0] + S[1] + S[2] + BIAS -> s24
//   Worst case |ACC| = 9*255*128 + 32768 = 326,528 < 2^23  (no overflow)
//   Latency : 3 cycles, fully pipelined (1 window / cycle).
//-----------------------------------------------------------------------------
module conv3x3_mac
  import cnn_acc_pkg::*;
(
  input  logic                        clk,
  input  logic                        rst_n,
  input  logic                        flush,     // drop data in flight
  input  logic                        in_valid,
  input  logic [8:0][PIX_W-1:0]       in_win,
  input  logic [7:0]                  in_row,
  input  logic [7:0]                  in_col,
  // coefficients (static during a frame)
  input  logic [8:0][COEF_W-1:0]      kernel,
  input  logic signed [BIAS_W-1:0]    bias,
  // result
  output logic                        out_valid,
  output logic signed [ACC_W-1:0]     out_acc,
  output logic [7:0]                  out_row,
  output logic [7:0]                  out_col
);

  // ---------------- Stage 1 : multiply ----------------
  logic signed [PROD_W-1:0] prod_q [9];
  logic                     v1;
  logic [7:0]               row1, col1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v1 <= 1'b0;
      row1 <= '0; col1 <= '0;
      for (int i = 0; i < 9; i++) prod_q[i] <= '0;
    end else begin
      v1 <= in_valid && !flush;
      if (in_valid) begin
        row1 <= in_row;
        col1 <= in_col;
        for (int i = 0; i < 9; i++)
          prod_q[i] <= $signed({1'b0, in_win[i]}) * $signed(kernel[i]);
      end
    end
  end

  // ---------------- Stage 2 : row sums ----------------
  logic signed [PSUM_W-1:0] psum_q [3];
  logic                     v2;
  logic [7:0]               row2, col2;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v2 <= 1'b0;
      row2 <= '0; col2 <= '0;
      for (int r = 0; r < 3; r++) psum_q[r] <= '0;
    end else begin
      v2 <= v1 && !flush;
      if (v1) begin
        row2 <= row1;
        col2 <= col1;
        for (int r = 0; r < 3; r++)
          psum_q[r] <= PSUM_W'(prod_q[3*r]) + PSUM_W'(prod_q[3*r+1])
                     + PSUM_W'(prod_q[3*r+2]);
      end
    end
  end

  // ---------------- Stage 3 : accumulate + bias ----------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_valid <= 1'b0;
      out_acc   <= '0;
      out_row   <= '0;
      out_col   <= '0;
    end else begin
      out_valid <= v2 && !flush;
      if (v2) begin
        out_row <= row2;
        out_col <= col2;
        out_acc <= ACC_W'(psum_q[0]) + ACC_W'(psum_q[1]) + ACC_W'(psum_q[2])
                 + ACC_W'(bias);
      end
    end
  end

endmodule : conv3x3_mac
