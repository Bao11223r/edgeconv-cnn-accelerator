//-----------------------------------------------------------------------------
// File        : cnn_acc_pkg.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : Shared constants, register map and types for the RTL.
//-----------------------------------------------------------------------------
package cnn_acc_pkg;

  // ---------------------------------------------------------------------------
  // Datapath sizing
  // ---------------------------------------------------------------------------
  localparam int PIX_W   = 8;    // unsigned input / output pixel
  localparam int COEF_W  = 8;    // signed kernel weight
  localparam int BIAS_W  = 16;   // signed bias
  localparam int PROD_W  = PIX_W + 1 + COEF_W;  // 17-bit signed product
  localparam int PSUM_W  = PROD_W + 2;          // 19-bit, sum of 3 products
  localparam int ACC_W   = 24;                  // final accumulator (signed)
  localparam int SHIFT_W = 5;                   // requant shift 0..31

  // Pipeline latency (accepted pixel -> push into output FIFO), in cycles.
  //   window(1) + mult(1) + add_row(1) + add_all(1) + quant(1) + pool(1)
  localparam int PIPE_LAT = 6;

  // ---------------------------------------------------------------------------
  // APB register map (byte addresses, 32-bit registers)
  // ---------------------------------------------------------------------------
  localparam logic [7:0] ADDR_CTRL     = 8'h00; // [0] START(W1S) [1] POOL_EN [2] IRQ_EN [3] ABORT(W1S)
  localparam logic [7:0] ADDR_STATUS   = 8'h04; // [0] BUSY [1] DONE [2] ERR_CFG [3] ERR_TLAST [4] ABORTED
  localparam logic [7:0] ADDR_IMG_SIZE = 8'h08; // [7:0] WIDTH  [23:16] HEIGHT
  localparam logic [7:0] ADDR_KERNEL0  = 8'h0C; // K0..K3 (byte lanes 0..3)
  localparam logic [7:0] ADDR_KERNEL1  = 8'h10; // K4..K7
  localparam logic [7:0] ADDR_KERNEL2  = 8'h14; // K8 in [7:0]
  localparam logic [7:0] ADDR_BIAS     = 8'h18; // [15:0] signed bias
  localparam logic [7:0] ADDR_QUANT    = 8'h1C; // [4:0] right-shift amount
  localparam logic [7:0] ADDR_IRQ_STAT = 8'h20; // [0] FRAME_DONE (W1C)
  localparam logic [7:0] ADDR_PIX_IN   = 8'h24; // RO: pixels accepted this frame
  localparam logic [7:0] ADDR_PIX_OUT  = 8'h28; // RO: pixels sent this frame
  localparam logic [7:0] ADDR_VERSION  = 8'h2C; // RO: IP version

  localparam logic [31:0] IP_VERSION   = 32'h434E_0110; // "CN" v1.10 (adds ABORT)

  // CTRL / STATUS bit positions
  localparam int CTRL_START_B   = 0;
  localparam int CTRL_POOL_B    = 1;
  localparam int CTRL_IRQ_B     = 2;
  localparam int CTRL_ABORT_B   = 3;

endpackage : cnn_acc_pkg
