//-----------------------------------------------------------------------------
// File        : cnn_ctrl.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : Frame-level control FSM.
//   IDLE --start & cfg OK--> RUN --all input taken & all output sent--> IDLE (done_pulse)
//   IDLE --start & cfg BAD--> IDLE (err_cfg_set)
//   RUN  --abort-------------> IDLE (abort_set; datapath and FIFO flushed,
//                                    no DONE, no IRQ, STATUS.ABORTED set)
//   - Generates s_tready with credit-based flow control: a new pixel is only
//     accepted when the output FIFO has room for every pixel still in flight
//     in the non-stallable datapath pipeline (PIPE_LAT stages).
//   - Checks that S_AXIS TLAST matches the programmed frame size.
//   - Generates TLAST for the last output pixel of the frame.
//-----------------------------------------------------------------------------
module cnn_ctrl
  import cnn_acc_pkg::*;
#(
  parameter int MAX_W = 128
)(
  input  logic        clk,
  input  logic        rst_n,
  // configuration
  input  logic        start_pulse,
  input  logic        abort_pulse,    // CTRL.ABORT written
  input  logic        cfg_pool_en,
  input  logic [7:0]  cfg_width,
  input  logic [7:0]  cfg_height,
  // stream handshakes
  input  logic        s_tvalid,
  input  logic        s_tlast,
  input  logic        fifo_space_ok,  // FIFO can absorb the whole pipeline
  input  logic        pipe_push,      // datapath pushes a pixel into FIFO
  input  logic        m_fire,         // M_AXIS beat accepted by sink
  output logic        s_tready,
  output logic        push_last,      // TLAST to store with this push
  // status
  output logic        busy,
  output logic        frame_start,    // 1-cycle: new frame accepted
  output logic        abort_set,      // 1-cycle: running frame aborted
  output logic        flush,          // 1-cycle: clear datapath + FIFO
  output logic        done_pulse,
  output logic        err_cfg_set,
  output logic        err_tlast_set,
  output logic [15:0] pix_in_cnt,     // max 128 x 255 = 32640
  output logic [15:0] pix_out_cnt
);

  typedef enum logic {S_IDLE = 1'b0, S_RUN = 1'b1} state_t;
  state_t state, state_nxt;

  logic        cfg_ok;
  logic [15:0] tot_in, exp_out;          // latched at frame start
  logic [15:0] in_cnt, push_cnt, out_cnt;
  logic [7:0]  ow, oh;                   // conv output size
  logic [15:0] n_in_q, n_conv_q, n_pool_q; // frame sizes, pre-computed
  logic        s_fire, all_in;

  // ---------------------------------------------------------------------------
  // Configuration check & expected sizes
  // ---------------------------------------------------------------------------
  // The three 8x8 products are registered every cycle from IMG_SIZE instead of
  // being computed in the frame_start cycle: this takes the multipliers off the
  // START -> counter path (it was the critical path after place & route).
  // IMG_SIZE can only change in an APB write, and START needs a later APB
  // transfer (>= 2 cycles), so the registered values are always up to date
  // when START arrives. POOL_EN is written together with START, so only the
  // final 2:1 select depends on it.
  assign ow = cfg_width  - 8'd2;
  assign oh = cfg_height - 8'd2;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      n_in_q   <= '0;
      n_conv_q <= '0;
      n_pool_q <= '0;
    end else begin
      n_in_q   <= {8'd0, cfg_width} * {8'd0, cfg_height};
      n_conv_q <= {8'd0, ow} * {8'd0, oh};
      n_pool_q <= {8'd0, ow >> 1} * {8'd0, oh >> 1};
    end
  end

  always_comb begin
    cfg_ok = (cfg_width  >= 8'd3) && (cfg_height >= 8'd3) &&
             ({24'd0, cfg_width} <= MAX_W);
    if (cfg_pool_en)
      cfg_ok = cfg_ok && (cfg_width >= 8'd4) && (cfg_height >= 8'd4);
  end

  // ---------------------------------------------------------------------------
  // FSM
  // ---------------------------------------------------------------------------
  assign all_in   = (in_cnt == tot_in);
  assign s_tready = (state == S_RUN) && !all_in && fifo_space_ok && !abort_pulse;
  assign s_fire   = s_tvalid && s_tready;
  assign busy     = (state == S_RUN);

  assign frame_start = (state == S_IDLE) && start_pulse && cfg_ok;
  assign err_cfg_set = (state == S_IDLE) && start_pulse && !cfg_ok;
  assign abort_set   = (state == S_RUN)  && abort_pulse;
  assign flush       = frame_start || abort_set;
  // Frame ends only when every input pixel has been accepted AND every
  // output pixel has been sent. (With pooling, trailing odd rows/cols produce
  // no output, so the last output can leave before the last input arrives.)
  assign done_pulse  = (state == S_RUN) && all_in && (out_cnt == exp_out) && !abort_pulse;

  always_comb begin
    state_nxt = state;
    case (state)
      S_IDLE: if (frame_start) state_nxt = S_RUN;
      S_RUN : if (done_pulse || abort_set) state_nxt = S_IDLE;
      default:                 state_nxt = S_IDLE;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) state <= S_IDLE;
    else        state <= state_nxt;
  end

  // ---------------------------------------------------------------------------
  // Counters
  // ---------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tot_in   <= '0;
      exp_out  <= '0;
      in_cnt   <= '0;
      push_cnt <= '0;
      out_cnt  <= '0;
    end else if (frame_start) begin
      tot_in   <= n_in_q;
      exp_out  <= cfg_pool_en ? n_pool_q : n_conv_q;
      in_cnt   <= '0;
      push_cnt <= '0;
      out_cnt  <= '0;
    end else begin
      if (s_fire)              in_cnt   <= in_cnt   + 16'd1;
      if (pipe_push)           push_cnt <= push_cnt + 16'd1;
      if (m_fire)              out_cnt  <= out_cnt  + 16'd1;   // outputs only exist while BUSY (SVA a_out_only_busy)
    end
  end

  assign push_last = (push_cnt == exp_out - 16'd1);

  // TLAST must be high exactly on the last input pixel of the frame
  assign err_tlast_set = s_fire && (s_tlast != (in_cnt == tot_in - 16'd1));

  assign pix_in_cnt  = in_cnt;
  assign pix_out_cnt = out_cnt;

endmodule : cnn_ctrl
