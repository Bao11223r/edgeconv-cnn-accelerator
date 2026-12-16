//-----------------------------------------------------------------------------
// File        : cnn_tb_defs.svh
// Description : Testbench-side constants (independent copy of the spec,
//               not imported from the RTL package on purpose).
//-----------------------------------------------------------------------------
`ifndef CNN_TB_DEFS_SVH
`define CNN_TB_DEFS_SVH

// Register map (from the spec, chapter 3)
localparam bit [7:0] REG_CTRL     = 8'h00;
localparam bit [7:0] REG_STATUS   = 8'h04;
localparam bit [7:0] REG_IMG_SIZE = 8'h08;
localparam bit [7:0] REG_KERNEL0  = 8'h0C;
localparam bit [7:0] REG_KERNEL1  = 8'h10;
localparam bit [7:0] REG_KERNEL2  = 8'h14;
localparam bit [7:0] REG_BIAS     = 8'h18;
localparam bit [7:0] REG_QUANT    = 8'h1C;
localparam bit [7:0] REG_IRQ_STAT = 8'h20;
localparam bit [7:0] REG_PIX_IN   = 8'h24;
localparam bit [7:0] REG_PIX_OUT  = 8'h28;
localparam bit [7:0] REG_VERSION  = 8'h2C;

localparam bit [31:0] EXP_VERSION = 32'h434E_0110;

// CTRL bits
localparam int CTRL_START   = 0;
localparam int CTRL_POOL_EN = 1;
localparam int CTRL_IRQ_EN  = 2;
localparam int CTRL_ABORT   = 3;

// STATUS bits
localparam int STS_BUSY      = 0;
localparam int STS_DONE      = 1;
localparam int STS_ERR_CFG   = 2;
localparam int STS_ERR_TLAST = 3;
localparam int STS_ABORTED   = 4;

// DUT build parameters (must match tb_top)
localparam int TB_MAX_W = 128;

// Kernel presets used by directed tests and coverage
typedef enum {
  K_RANDOM,     // fully random signed weights
  K_IDENTITY,   // center = 1
  K_BOX,        // all ones (blur)
  K_SOBEL_X,    // horizontal gradient
  K_LAPLACE,    // edge detection
  K_SHARPEN,
  K_MAX_POS,    // all +127  (accumulator max)
  K_MAX_NEG     // all -128  (accumulator min)
} kernel_mode_e;

// Input image patterns
typedef enum {
  P_RANDOM,
  P_RAMP,
  P_ZERO,
  P_FULL,       // all 255
  P_CHECKER
} pix_pattern_e;

// TLAST error injection on S_AXIS
typedef enum {
  TL_OK,        // TLAST on the last pixel only
  TL_EARLY,     // TLAST one beat early (and not on the last pixel)
  TL_MISSING    // no TLAST at all
} tlast_mode_e;

// Where in the frame an ABORT / reset was applied (coverage)
typedef enum {
  PH_NO_INPUT,  // before the first pixel was accepted
  PH_MID_INPUT, // part of the frame accepted
  PH_ALL_INPUT  // every pixel accepted, results still queued
} abort_phase_e;

// Classification of an output pixel (for coverage)
typedef enum {
  PIX_RELU_ZERO,  // accumulator < 0 -> clamped to 0
  PIX_SATURATED,  // value > 255 after shift -> 255
  PIX_NORMAL
} pix_kind_e;

`endif
