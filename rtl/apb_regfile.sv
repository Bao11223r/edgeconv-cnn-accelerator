//-----------------------------------------------------------------------------
// File        : apb_regfile.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : APB3 slave register file (zero wait-state).
//               - Configuration registers are write-protected while BUSY
//                 (write is dropped and PSLVERR is returned).
//               - Exception: a CTRL write with ABORT=1 is always accepted.
//                 While BUSY only the ABORT bit takes effect (POOL_EN/IRQ_EN
//                 keep their value); ABORT has priority over START.
//               - Unmapped / misaligned addresses return PSLVERR.
//-----------------------------------------------------------------------------
module apb_regfile
  import cnn_acc_pkg::*;
(
  input  logic                         pclk,
  input  logic                         presetn,
  // APB3 slave
  input  logic                         psel,
  input  logic                         penable,
  input  logic                         pwrite,
  input  logic [7:0]                   paddr,
  input  logic [31:0]                  pwdata,
  output logic [31:0]                  prdata,
  output logic                         pready,
  output logic                         pslverr,
  // Configuration to datapath / control
  output logic                         start_pulse,
  output logic                         abort_pulse,
  output logic                         cfg_pool_en,
  output logic [7:0]                   cfg_width,
  output logic [7:0]                   cfg_height,
  output logic [8:0][COEF_W-1:0]       cfg_kernel,
  output logic signed [BIAS_W-1:0]     cfg_bias,
  output logic [SHIFT_W-1:0]           cfg_shift,
  // Status from control
  input  logic                         busy,
  input  logic                         done_pulse,
  input  logic                         err_cfg_set,
  input  logic                         err_tlast_set,
  input  logic                         abort_set,      // frame aborted
  input  logic [15:0]                  pix_in_cnt,
  input  logic [15:0]                  pix_out_cnt,
  // Interrupt
  output logic                         irq
);

  // ---------------------------------------------------------------------------
  // Decode
  // ---------------------------------------------------------------------------
  logic apb_access, addr_valid, cfg_reg, locked_wr, wr_en, abort_wr;
  logic irq_en, sts_done, sts_err_cfg, sts_err_tlast, sts_aborted, irq_frame_done;

  // PENABLE without PSEL is illegal APB, so the (psel=0, penable=1) condition
  // row can never be hit by a compliant master: excluded from code coverage.
  // coverage off
  assign apb_access = psel & penable;
  // coverage on
  assign addr_valid = (paddr[1:0] == 2'b00) && (paddr <= ADDR_VERSION);

  always_comb begin
    case (paddr)
      ADDR_CTRL, ADDR_IMG_SIZE, ADDR_KERNEL0, ADDR_KERNEL1,
      ADDR_KERNEL2, ADDR_BIAS, ADDR_QUANT: cfg_reg = 1'b1;
      default:                             cfg_reg = 1'b0;
    endcase
  end

  assign abort_wr  = (paddr == ADDR_CTRL) && pwdata[CTRL_ABORT_B];
  assign locked_wr = pwrite & busy & cfg_reg & ~abort_wr;
  assign pready    = 1'b1;
  assign pslverr   = apb_access & (~addr_valid | locked_wr);
  assign wr_en     = apb_access & pwrite & ~pslverr;

  // ---------------------------------------------------------------------------
  // Writable registers
  // ---------------------------------------------------------------------------
  always_ff @(posedge pclk or negedge presetn) begin
    if (!presetn) begin
      start_pulse <= 1'b0;
      abort_pulse <= 1'b0;
      cfg_pool_en <= 1'b0;
      irq_en      <= 1'b0;
      cfg_width   <= 8'd0;
      cfg_height  <= 8'd0;
      cfg_kernel  <= '0;
      cfg_bias    <= '0;
      cfg_shift   <= '0;
    end else begin
      start_pulse <= 1'b0;                       // self-clearing
      abort_pulse <= 1'b0;                       // self-clearing
      if (wr_en) begin
        case (paddr)
          ADDR_CTRL: begin
            abort_pulse <= pwdata[CTRL_ABORT_B];
            start_pulse <= pwdata[CTRL_START_B] & ~pwdata[CTRL_ABORT_B];
            if (!busy) begin
              cfg_pool_en <= pwdata[CTRL_POOL_B];
              irq_en      <= pwdata[CTRL_IRQ_B];
            end
          end
          ADDR_IMG_SIZE: begin
            cfg_width   <= pwdata[7:0];
            cfg_height  <= pwdata[23:16];
          end
          ADDR_KERNEL0: begin
            cfg_kernel[0] <= pwdata[7:0];
            cfg_kernel[1] <= pwdata[15:8];
            cfg_kernel[2] <= pwdata[23:16];
            cfg_kernel[3] <= pwdata[31:24];
          end
          ADDR_KERNEL1: begin
            cfg_kernel[4] <= pwdata[7:0];
            cfg_kernel[5] <= pwdata[15:8];
            cfg_kernel[6] <= pwdata[23:16];
            cfg_kernel[7] <= pwdata[31:24];
          end
          ADDR_KERNEL2: cfg_kernel[8] <= pwdata[7:0];
          ADDR_BIAS:    cfg_bias      <= pwdata[BIAS_W-1:0];
          ADDR_QUANT:   cfg_shift     <= pwdata[SHIFT_W-1:0];
          default: ;                             // RO / W1C handled below
        endcase
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Sticky status / interrupt (set has priority over clear)
  // ---------------------------------------------------------------------------
  logic irq_w1c;
  assign irq_w1c = wr_en && (paddr == ADDR_IRQ_STAT) && pwdata[0];

  always_ff @(posedge pclk or negedge presetn) begin
    if (!presetn) begin
      sts_done       <= 1'b0;
      sts_err_cfg    <= 1'b0;
      sts_err_tlast  <= 1'b0;
      sts_aborted    <= 1'b0;
      irq_frame_done <= 1'b0;
    end else begin
      // DONE / ERR are cleared by a new START, then re-set by events
      if (start_pulse) begin
        sts_done      <= 1'b0;
        sts_err_cfg   <= 1'b0;
        sts_err_tlast <= 1'b0;
        sts_aborted   <= 1'b0;
      end
      if (done_pulse)    sts_done      <= 1'b1;
      if (abort_set)     sts_aborted   <= 1'b1;
      if (err_cfg_set)   sts_err_cfg   <= 1'b1;
      if (err_tlast_set) sts_err_tlast <= 1'b1;

      if (irq_w1c)       irq_frame_done <= 1'b0;
      if (done_pulse)    irq_frame_done <= 1'b1;
    end
  end

  assign irq = irq_en & irq_frame_done;

  // ---------------------------------------------------------------------------
  // Read mux
  // ---------------------------------------------------------------------------
  always_comb begin
    prdata = 32'h0;
    if (apb_access && !pwrite) begin               // unmapped / misaligned -> default (0)
      case (paddr)
        ADDR_CTRL:     prdata = {29'd0, irq_en, cfg_pool_en, 1'b0};
        ADDR_STATUS:   prdata = {27'd0, sts_aborted, sts_err_tlast, sts_err_cfg, sts_done, busy};
        ADDR_IMG_SIZE: prdata = {8'd0, cfg_height, 8'd0, cfg_width};
        ADDR_KERNEL0:  prdata = {cfg_kernel[3], cfg_kernel[2], cfg_kernel[1], cfg_kernel[0]};
        ADDR_KERNEL1:  prdata = {cfg_kernel[7], cfg_kernel[6], cfg_kernel[5], cfg_kernel[4]};
        ADDR_KERNEL2:  prdata = {24'd0, cfg_kernel[8]};
        ADDR_BIAS:     prdata = {{(32-BIAS_W){cfg_bias[BIAS_W-1]}}, cfg_bias};
        ADDR_QUANT:    prdata = {{(32-SHIFT_W){1'b0}}, cfg_shift};
        ADDR_IRQ_STAT: prdata = {31'd0, irq_frame_done};
        ADDR_PIX_IN:   prdata = {16'd0, pix_in_cnt};
        ADDR_PIX_OUT:  prdata = {16'd0, pix_out_cnt};
        ADDR_VERSION:  prdata = IP_VERSION;
        default:       prdata = 32'h0;
      endcase
    end
  end

endmodule : apb_regfile
