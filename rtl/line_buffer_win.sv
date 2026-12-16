//-----------------------------------------------------------------------------
// File        : line_buffer_win.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : 2-line buffer + 3x3 sliding window generator.
//   Pixels arrive in raster order (col 0..W-1, row 0..H-1).
//   For a pixel at (row r, col c):
//     lb0[c] holds pixel (r-1, c), lb1[c] holds pixel (r-2, c)
//   Three 3-tap shift registers form the window covering
//   rows r-2..r and cols c-2..c. A window is valid when r>=2 and c>=2
//   ("valid" convolution, no padding). Latency: 1 cycle.
//
//   Window index (row-major, matches kernel K0..K8):
//       win[0] win[1] win[2]     <- row r-2
//       win[3] win[4] win[5]     <- row r-1
//       win[6] win[7] win[8]     <- row r
//-----------------------------------------------------------------------------
module line_buffer_win
  import cnn_acc_pkg::*;
#(
  parameter int MAX_W = 128
)(
  input  logic                    clk,
  input  logic                    rst_n,
  input  logic                    flush,       // new frame or abort
  input  logic [7:0]              cfg_width,
  // pixel input (one beat per cycle when in_valid)
  input  logic                    in_valid,
  input  logic [PIX_W-1:0]        in_pix,
  // window output
  output logic                    win_valid,
  output logic [8:0][PIX_W-1:0]   win,
  output logic [7:0]              win_row,   // conv-output row  (r-2)
  output logic [7:0]              win_col    // conv-output col  (c-2)
);

  localparam int AW = $clog2(MAX_W);

  logic [PIX_W-1:0] lb0 [MAX_W];   // previous line      (r-1)
  logic [PIX_W-1:0] lb1 [MAX_W];   // two lines before   (r-2)
  logic [7:0]       col, row;
  logic [PIX_W-1:0] tap_r2, tap_r1;
  logic [2:0][PIX_W-1:0] sr_top, sr_mid, sr_bot;   // [2] newest column

  assign tap_r2 = lb1[col[AW-1:0]];
  assign tap_r1 = lb0[col[AW-1:0]];

  // ---------------------------------------------------------------------------
  // Raster position counters
  // ---------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      col <= '0;
      row <= '0;
    end else if (flush) begin
      col <= '0;
      row <= '0;
    end else if (in_valid) begin
      if (col == cfg_width - 8'd1) begin
        col <= '0;
        row <= row + 8'd1;
      end else begin
        col <= col + 8'd1;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Line memories (inferred as distributed / block RAM, no reset needed)
  // ---------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (in_valid) begin
      lb1[col[AW-1:0]] <= tap_r1;
      lb0[col[AW-1:0]] <= in_pix;
    end
  end

  // ---------------------------------------------------------------------------
  // Window shift registers + valid
  // ---------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sr_top    <= '0;
      sr_mid    <= '0;
      sr_bot    <= '0;
      win_valid <= 1'b0;
      win_row   <= '0;
      win_col   <= '0;
    end else begin
      win_valid <= in_valid && (col >= 8'd2) && (row >= 8'd2) && !flush;
      if (in_valid) begin
        sr_top  <= {tap_r2, sr_top[2:1]};
        sr_mid  <= {tap_r1, sr_mid[2:1]};
        sr_bot  <= {in_pix, sr_bot[2:1]};
        win_row <= row - 8'd2;
        win_col <= col - 8'd2;
      end
    end
  end

  // sr_x[0] = oldest column (c-2), sr_x[2] = newest column (c)
  // win[8:6] = bottom row, win[5:3] = middle row, win[2:0] = top row
  assign win = {sr_bot, sr_mid, sr_top};

endmodule : line_buffer_win
