//-----------------------------------------------------------------------------
// File        : test_func.svh
// Description : Directed functional tests (VPlan FUNC-xx)
//   test_smoke      : 8x8 ramp, identity kernel, no pool        (FUNC-01)
//   test_kernels    : every kernel preset x pool on/off         (FUNC-02..04)
//   test_pool       : max-pool with even/odd sizes              (FUNC-05,06)
//   test_corner_size: min/max width & height                    (FUNC-07)
//   test_saturation : ReLU clamp, saturation, bias/shift limits (FUNC-08,09)
//-----------------------------------------------------------------------------

// -----------------------------------------------------------------------------
class test_smoke extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_smoke"; endfunction

  virtual task body();
    cnn_frame_cfg cfg = new_cfg();
    cfg.width = 8;  cfg.height = 8;  cfg.pool_en = 0;
    cfg.kmode = K_IDENTITY;  cfg.bias = 0;  cfg.shift = 0;  cfg.pattern = P_RAMP;
    cfg.finalize();
    env.run_frame(cfg);   // expected output = inner 6x6 of the ramp
  endtask
endclass : test_smoke

// -----------------------------------------------------------------------------
class test_kernels extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_kernels"; endfunction

  virtual task body();
    kernel_mode_e km;
    km = km.first();
    do begin
      for (int p = 0; p < 2; p++) begin
        cnn_frame_cfg cfg = new_cfg();
        cfg.kmode   = km;
        cfg.pool_en = p;
        cfg.pattern = P_RANDOM;
        cfg.width   = $urandom_range(8, 32);
        cfg.height  = $urandom_range(8, 16);
        cfg.finalize();
        env.run_frame(cfg);
      end
      km = km.next();
    end while (km != km.first());
  endtask
endclass : test_kernels

// -----------------------------------------------------------------------------
class test_pool extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_pool"; endfunction

  virtual task body();
    // all four parity combinations of the conv output size
    int unsigned sizes[4][2] = '{'{10, 10}, '{11, 10}, '{10, 11}, '{11, 11}};
    foreach (sizes[i]) begin
      cnn_frame_cfg cfg = new_cfg();
      cfg.width = sizes[i][0];  cfg.height = sizes[i][1];  cfg.pool_en = 1;
      cfg.finalize();
      env.run_frame(cfg);
    end
    // smallest legal pooled frame (1x1 output) and random ones
    begin
      cnn_frame_cfg cfg = new_cfg();
      cfg.width = 4;  cfg.height = 4;  cfg.pool_en = 1;
      cfg.finalize();
      env.run_frame(cfg);
    end
    repeat (get_int_arg("NUM_FRAMES", 10)) begin
      cnn_frame_cfg cfg = new_cfg();
      cfg.pool_en = 1;
      if (cfg.width  < 4) cfg.width  = 4;
      if (cfg.height < 4) cfg.height = 4;
      cfg.finalize();
      env.run_frame(cfg);
    end
  endtask
endclass : test_pool

// -----------------------------------------------------------------------------
class test_corner_size extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_corner_size"; endfunction

  task one(int unsigned w, int unsigned h, bit pool);
    cnn_frame_cfg cfg = new_cfg();
    cfg.width = w;  cfg.height = h;  cfg.pool_en = pool;  cfg.kmode = K_RANDOM;
    cfg.finalize();
    env.run_frame(cfg);
  endtask

  virtual task body();
    one(3,        3,   0);   // 1x1 output
    one(TB_MAX_W, 3,   0);   // widest line, single output row
    one(3,        64,  0);   // single output column
    one(4,        4,   1);
    one(TB_MAX_W, 4,   1);
    one(TB_MAX_W, 128, 0);   // large frame, full line-buffer usage
    one(TB_MAX_W, 255, 1);   // max height register value
    one(TB_MAX_W, 255, 0);   // largest frame: 32640 in / 31878 out (counter MSBs)
    one(3,        3,   0);   // ...and a small one after it, so the counter MSBs fall again
  endtask
endclass : test_corner_size

// -----------------------------------------------------------------------------
class test_saturation extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_saturation"; endfunction

  task one(kernel_mode_e km, pix_pattern_e pat, int b_val, int unsigned sh);
    cnn_frame_cfg cfg = new_cfg();
    cfg.kmode = km;  cfg.pattern = pat;  cfg.bias = b_val;  cfg.shift = sh;
    cfg.width = 16;  cfg.height = 8;
    cfg.finalize();
    env.run_frame(cfg);
  endtask

  virtual task body();
    one(K_MAX_POS, P_FULL,   32767,  0);   // max accumulator  -> 255
    one(K_MAX_POS, P_FULL,   32767,  31);  // max shift        -> 0
    one(K_MAX_NEG, P_FULL,  -32768,  0);   // min accumulator  -> 0 (ReLU)
    one(K_IDENTITY, P_ZERO,  300,    0);   // bias only        -> saturate
    one(K_IDENTITY, P_ZERO,  -1,     0);   // bias only        -> ReLU 0
    one(K_IDENTITY, P_FULL,  0,      0);   // pass-through 255
    one(K_LAPLACE,  P_CHECKER, 0,    0);   // strong +/- edges
    one(K_SOBEL_X,  P_RAMP,  0,      1);
  endtask
endclass : test_saturation
