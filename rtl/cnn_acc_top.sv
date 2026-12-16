//-----------------------------------------------------------------------------
// File        : cnn_acc_top.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : Top level.
//
//   APB3 slave  --> apb_regfile --> cfg (kernel, bias, shift, size, pool_en)
//   S_AXIS (8b) --> line_buffer_win --> conv3x3_mac --> relu_quant
//               --> maxpool2x2 --> sync_fifo --> M_AXIS (8b)
//   cnn_ctrl    : frame FSM, credit flow control, TLAST gen/check, IRQ events
//   flush       : frame_start | abort_set, clears every pipeline valid bit,
//                 the window counters and the output FIFO (soft abort).
//
//   Single clock domain (APB PCLK = AXI-Stream ACLK), active-low async reset.
//-----------------------------------------------------------------------------
module cnn_acc_top
  import cnn_acc_pkg::*;
#(
  parameter int MAX_W      = 128,   // max image width  (power of 2)
  parameter int FIFO_DEPTH = 16     // output FIFO depth (power of 2, > PIPE_LAT)
)(
  input  logic               clk,
  input  logic               rst_n,
  // ---------------- APB3 slave ----------------
  input  logic               psel,
  input  logic               penable,
  input  logic               pwrite,
  input  logic [7:0]         paddr,
  input  logic [31:0]        pwdata,
  output logic [31:0]        prdata,
  output logic               pready,
  output logic               pslverr,
  // ---------------- AXI4-Stream slave (pixels in) ----------------
  input  logic               s_axis_tvalid,
  output logic               s_axis_tready,
  input  logic [PIX_W-1:0]   s_axis_tdata,
  input  logic               s_axis_tlast,
  // ---------------- AXI4-Stream master (feature map out) ----------------
  output logic               m_axis_tvalid,
  input  logic               m_axis_tready,
  output logic [PIX_W-1:0]   m_axis_tdata,
  output logic               m_axis_tlast,
  // ---------------- Interrupt ----------------
  output logic               irq
);

  // synopsys translate_off
  initial begin
    if (FIFO_DEPTH <= PIPE_LAT)
      $fatal(1, "FIFO_DEPTH (%0d) must be > PIPE_LAT (%0d)", FIFO_DEPTH, PIPE_LAT);
  end
  // synopsys translate_on

  // ---------------------------------------------------------------------------
  // Internal signals
  // ---------------------------------------------------------------------------
  logic                       start_pulse, abort_pulse, busy, done_pulse;
  /* verilator lint_off UNUSEDSIGNAL */
  logic                       frame_start;   // observed by the bound SVA only
  logic                       fifo_full;     // idem (a_fifo_no_overflow)
  /* verilator lint_on UNUSEDSIGNAL */
  logic                       abort_set, flush;
  logic                       err_cfg_set, err_tlast_set;
  logic                       cfg_pool_en;
  logic [7:0]                 cfg_width, cfg_height;
  logic [8:0][COEF_W-1:0]     cfg_kernel;
  logic signed [BIAS_W-1:0]   cfg_bias;
  logic [SHIFT_W-1:0]         cfg_shift;
  logic [15:0]                pix_in_cnt, pix_out_cnt;

  logic                       s_fire, m_fire;
  logic                       win_valid;
  logic [8:0][PIX_W-1:0]      win;
  logic [7:0]                 win_row, win_col;
  logic                       acc_valid;
  logic signed [ACC_W-1:0]    acc;
  logic [7:0]                 acc_row, acc_col;
  logic                       q_valid;
  logic [PIX_W-1:0]           q_pix;
  logic [7:0]                 q_row, q_col;
  logic                       pool_valid;
  logic [PIX_W-1:0]           pool_pix;
  logic                       push_last, fifo_empty, fifo_space_ok;
  logic [$clog2(FIFO_DEPTH):0] fifo_count;
  logic [PIX_W:0]             fifo_rdata;

  assign s_fire = s_axis_tvalid & s_axis_tready;
  assign m_fire = m_axis_tvalid & m_axis_tready;
  localparam int CW = $clog2(FIFO_DEPTH) + 1;
  assign fifo_space_ok = (fifo_count < CW'(FIFO_DEPTH - PIPE_LAT));  // credit check

  // ---------------------------------------------------------------------------
  // Register file
  // ---------------------------------------------------------------------------
  apb_regfile u_regfile (
    .pclk          (clk),
    .presetn       (rst_n),
    .psel          (psel),
    .penable       (penable),
    .pwrite        (pwrite),
    .paddr         (paddr),
    .pwdata        (pwdata),
    .prdata        (prdata),
    .pready        (pready),
    .pslverr       (pslverr),
    .start_pulse   (start_pulse),
    .abort_pulse   (abort_pulse),
    .cfg_pool_en   (cfg_pool_en),
    .cfg_width     (cfg_width),
    .cfg_height    (cfg_height),
    .cfg_kernel    (cfg_kernel),
    .cfg_bias      (cfg_bias),
    .cfg_shift     (cfg_shift),
    .busy          (busy),
    .done_pulse    (done_pulse),
    .err_cfg_set   (err_cfg_set),
    .err_tlast_set (err_tlast_set),
    .abort_set     (abort_set),
    .pix_in_cnt    (pix_in_cnt),
    .pix_out_cnt   (pix_out_cnt),
    .irq           (irq)
  );

  // ---------------------------------------------------------------------------
  // Control
  // ---------------------------------------------------------------------------
  cnn_ctrl #(.MAX_W(MAX_W)) u_ctrl (
    .clk           (clk),
    .rst_n         (rst_n),
    .start_pulse   (start_pulse),
    .abort_pulse   (abort_pulse),
    .cfg_pool_en   (cfg_pool_en),
    .cfg_width     (cfg_width),
    .cfg_height    (cfg_height),
    .s_tvalid      (s_axis_tvalid),
    .s_tlast       (s_axis_tlast),
    .fifo_space_ok (fifo_space_ok),
    .pipe_push     (pool_valid),
    .m_fire        (m_fire),
    .s_tready      (s_axis_tready),
    .push_last     (push_last),
    .busy          (busy),
    .frame_start   (frame_start),
    .abort_set     (abort_set),
    .flush         (flush),
    .done_pulse    (done_pulse),
    .err_cfg_set   (err_cfg_set),
    .err_tlast_set (err_tlast_set),
    .pix_in_cnt    (pix_in_cnt),
    .pix_out_cnt   (pix_out_cnt)
  );

  // ---------------------------------------------------------------------------
  // Datapath
  // ---------------------------------------------------------------------------
  line_buffer_win #(.MAX_W(MAX_W)) u_linebuf (
    .clk         (clk),
    .rst_n       (rst_n),
    .flush       (flush),
    .cfg_width   (cfg_width),
    .in_valid    (s_fire),
    .in_pix      (s_axis_tdata),
    .win_valid   (win_valid),
    .win         (win),
    .win_row     (win_row),
    .win_col     (win_col)
  );

  conv3x3_mac u_mac (
    .clk       (clk),
    .rst_n     (rst_n),
    .flush     (flush),
    .in_valid  (win_valid),
    .in_win    (win),
    .in_row    (win_row),
    .in_col    (win_col),
    .kernel    (cfg_kernel),
    .bias      (cfg_bias),
    .out_valid (acc_valid),
    .out_acc   (acc),
    .out_row   (acc_row),
    .out_col   (acc_col)
  );

  relu_quant u_relu_quant (
    .clk       (clk),
    .rst_n     (rst_n),
    .flush     (flush),
    .shift     (cfg_shift),
    .in_valid  (acc_valid),
    .in_acc    (acc),
    .in_row    (acc_row),
    .in_col    (acc_col),
    .out_valid (q_valid),
    .out_pix   (q_pix),
    .out_row   (q_row),
    .out_col   (q_col)
  );

  maxpool2x2 #(.MAX_W(MAX_W)) u_maxpool (
    .clk       (clk),
    .rst_n     (rst_n),
    .flush     (flush),
    .pool_en   (cfg_pool_en),
    .in_valid  (q_valid),
    .in_pix    (q_pix),
    .in_row    (q_row),
    .in_col    (q_col),
    .out_valid (pool_valid),
    .out_pix   (pool_pix)
  );

  // ---------------------------------------------------------------------------
  // Output FIFO : {tlast, tdata}
  // ---------------------------------------------------------------------------
  sync_fifo #(.WIDTH(PIX_W+1), .DEPTH(FIFO_DEPTH)) u_ofifo (
    .clk   (clk),
    .rst_n (rst_n),
    .clr   (flush),
    .push  (pool_valid),
    .wdata ({push_last, pool_pix}),
    .pop   (m_fire),
    .rdata (fifo_rdata),
    .full  (fifo_full),
    .empty (fifo_empty),
    .count (fifo_count)
  );

  assign m_axis_tvalid = ~fifo_empty;
  assign m_axis_tlast  = fifo_rdata[PIX_W];
  assign m_axis_tdata  = fifo_rdata[PIX_W-1:0];

endmodule : cnn_acc_top
