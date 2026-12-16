//-----------------------------------------------------------------------------
// File        : cnn_frame_cfg.svh
// Description : Frame-level stimulus object: image size, mode, kernel,
//               bias, shift, pixel data and error-injection knobs.
//-----------------------------------------------------------------------------
class cnn_frame_cfg;

  // ---------------- random fields ----------------
  rand bit [7:0]          width;
  rand bit [7:0]          height;
  rand bit                pool_en;
  rand kernel_mode_e      kmode;
  rand bit signed [7:0]   kernel[9];
  rand bit signed [15:0]  bias;
  rand bit [4:0]          shift;
  rand pix_pattern_e      pattern;

  // ---------------- non-random knobs ----------------
  bit                     irq_en       = 1;
  tlast_mode_e            tlast_mode = TL_OK;    // S_AXIS TLAST error injection
  int unsigned            frame_id;
  bit [7:0]               pixels[$];             // raster order, W*H

  static int unsigned     next_id = 0;

  // ---------------- constraints ----------------
  constraint c_size {
    width  inside {[3:TB_MAX_W]};
    height inside {[3:64]};               // keep random sims fast
    width  dist { 3 := 5, [4:16] :/ 40, [17:64] :/ 35, [65:TB_MAX_W-1] :/ 15, TB_MAX_W := 5 };
    height dist { 3 := 5, [4:16] :/ 50, [17:64] :/ 45 };
  }
  constraint c_pool {
    pool_en -> (width >= 4 && height >= 4);
  }
  constraint c_kmode {
    kmode dist { K_RANDOM := 50, K_IDENTITY := 8, K_BOX := 8, K_SOBEL_X := 8,
                 K_LAPLACE := 8, K_SHARPEN := 8, K_MAX_POS := 5, K_MAX_NEG := 5 };
  }
  constraint c_bias  { bias dist { 0 := 30, [-32768:-1] :/ 35, [1:32767] :/ 35 }; }
  constraint c_shift { shift dist { 0 := 15, [1:4] :/ 45, [5:10] :/ 30, [11:31] :/ 10 }; }
  constraint c_pat   { pattern dist { P_RANDOM := 60, P_RAMP := 10, P_ZERO := 10,
                                      P_FULL := 10, P_CHECKER := 10 }; }

  function new();
    frame_id = next_id++;
  endfunction

  // ---------------------------------------------------------------------------
  // Randomization entry point.
  //   Default      : SystemVerilog constraint solver (randomize()).
  //   +define+NO_SVV : weighted $urandom generator with the same distributions,
  //                  for simulators without a testbench/verification license
  //                  (e.g. Questa Intel FPGA Starter Edition).
  // Tests may override any field afterwards, then MUST call finalize().
  // ---------------------------------------------------------------------------
  function bit do_randomize();
`ifdef NO_SVV
    manual_randomize();
    return 1;
`else
    return this.randomize();
`endif
  endfunction

  function void manual_randomize();
    int unsigned p;
    p = $urandom_range(0, 99);
    if      (p < 5)  width = 3;
    else if (p < 45) width = $urandom_range(4, 16);
    else if (p < 80) width = $urandom_range(17, 64);
    else if (p < 95) width = $urandom_range(65, TB_MAX_W - 1);
    else             width = TB_MAX_W;
    p = $urandom_range(0, 99);
    if      (p < 5)  height = 3;
    else if (p < 55) height = $urandom_range(4, 16);
    else             height = $urandom_range(17, 64);
    pool_en = $urandom_range(0, 1);
    p = $urandom_range(0, 99);
    if      (p < 50) kmode = K_RANDOM;
    else if (p < 58) kmode = K_IDENTITY;
    else if (p < 66) kmode = K_BOX;
    else if (p < 74) kmode = K_SOBEL_X;
    else if (p < 82) kmode = K_LAPLACE;
    else if (p < 90) kmode = K_SHARPEN;
    else if (p < 95) kmode = K_MAX_POS;
    else             kmode = K_MAX_NEG;
    foreach (kernel[i]) kernel[i] = 8'($urandom_range(0, 255));
    p = $urandom_range(0, 99);
    if      (p < 30) bias = 0;
    else if (p < 65) bias = -16'sd1 - 16'($urandom_range(0, 32767));
    else             bias = 16'($urandom_range(1, 32767));
    p = $urandom_range(0, 99);
    if      (p < 15) shift = 0;
    else if (p < 60) shift = $urandom_range(1, 4);
    else if (p < 90) shift = $urandom_range(5, 10);
    else             shift = $urandom_range(11, 31);
    p = $urandom_range(0, 99);
    if      (p < 60) pattern = P_RANDOM;
    else if (p < 70) pattern = P_RAMP;
    else if (p < 80) pattern = P_ZERO;
    else if (p < 90) pattern = P_FULL;
    else             pattern = P_CHECKER;
  endfunction

  // Apply kernel preset, enforce pool legality and build the pixel array.
  // (Large dynamic arrays are not given to the solver -> faster.)
  function void finalize();
    if (pool_en && (width < 4 || height < 4)) pool_en = 0;
    apply_kernel_preset();
    gen_pixels();
  endfunction

  function void apply_kernel_preset();
    case (kmode)
      K_IDENTITY: kernel = '{0,0,0, 0,1,0, 0,0,0};
      K_BOX     : kernel = '{1,1,1, 1,1,1, 1,1,1};
      K_SOBEL_X : kernel = '{-1,0,1, -2,0,2, -1,0,1};
      K_LAPLACE : kernel = '{0,-1,0, -1,4,-1, 0,-1,0};
      K_SHARPEN : kernel = '{0,-1,0, -1,5,-1, 0,-1,0};
      K_MAX_POS : kernel = '{127,127,127, 127,127,127, 127,127,127};
      K_MAX_NEG : kernel = '{-128,-128,-128, -128,-128,-128, -128,-128,-128};
      default   : ;  // K_RANDOM keeps solver values
    endcase
  endfunction

  function void gen_pixels();
    pixels.delete();
    for (int r = 0; r < height; r++)
      for (int c = 0; c < width; c++)
        case (pattern)
          P_RAMP   : pixels.push_back(8'((r * width + c) & 8'hFF));
          P_ZERO   : pixels.push_back(8'h00);
          P_FULL   : pixels.push_back(8'hFF);
          P_CHECKER: pixels.push_back(((r ^ c) & 1) ? 8'hFF : 8'h00);
          default  : pixels.push_back(8'($urandom_range(0, 255)));
        endcase
  endfunction

  // ---------------- helpers ----------------
  function int unsigned conv_w();  return width  - 2;  endfunction
  function int unsigned conv_h();  return height - 2;  endfunction
  function int unsigned out_w();   return pool_en ? conv_w() / 2 : conv_w(); endfunction
  function int unsigned out_h();   return pool_en ? conv_h() / 2 : conv_h(); endfunction
  function int unsigned num_in();  return width * height; endfunction
  function int unsigned num_out(); return out_w() * out_h(); endfunction

  function bit is_valid();
    if (width < 3 || height < 3 || width > TB_MAX_W) return 0;
    if (pool_en && (width < 4 || height < 4))        return 0;
    return 1;
  endfunction

  function bit [31:0] pack_kernel(int base);
    return {kernel[base+3], kernel[base+2], kernel[base+1], kernel[base]};
  endfunction

  function string sprint();
    return $sformatf("frame#%0d %0dx%0d pool=%0b kmode=%s bias=%0d shift=%0d pat=%s tlast=%s -> out %0dx%0d",
                     frame_id, width, height, pool_en, kmode.name(), bias, shift,
                     pattern.name(), tlast_mode.name(), out_w(), out_h());
  endfunction

endclass : cnn_frame_cfg
