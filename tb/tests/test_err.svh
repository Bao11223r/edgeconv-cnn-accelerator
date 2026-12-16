//-----------------------------------------------------------------------------
// File        : test_err.svh
// Description : Error handling, protection and interrupt tests (VPlan ERR-xx, IRQ-xx)
//   test_err_cfg   : illegal frame size -> ERR_CFG, no start   (ERR-01)
//   test_err_tlast : TLAST early or missing -> ERR_TLAST       (ERR-04, ERR-07)
//   test_busy_lock : config writes rejected while BUSY         (ERR-03)
//   test_irq       : IRQ_EN masking, level IRQ, W1C            (IRQ-01..03)
//-----------------------------------------------------------------------------

// -----------------------------------------------------------------------------
class test_err_cfg extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_err_cfg"; endfunction

  task bad_start(int unsigned w, int unsigned h, bit pool);
    cnn_frame_cfg cfg = new();          // not randomized: deliberately illegal
    cfg.width   = w;
    cfg.height  = h;
    cfg.pool_en = pool;
    tb_log::info("TEST", $sformatf("illegal cfg %0dx%0d pool=%0b", w, h, pool));
    env.program_frame(cfg);
    env.apb.wr(REG_CTRL, env.ctrl_word(cfg, 1));
    env.wait_cycles(10);
    // BUSY=0, DONE=0, ERR_CFG=1 ; DUT must not accept pixels
    env.apb.rd_check(REG_STATUS, 32'h4, 32'hF, "ERR_CFG");
    tb_log::check(env.s_vif.tready === 1'b0, "TEST", "S_AXIS TREADY high after illegal START");
    tb_log::check(env.apb_vif.irq === 1'b0, "TEST", "IRQ raised for illegal START");
  endtask

  virtual task body();
    cnn_frame_cfg good;
    bad_start(2,   8,   0);
    bad_start(8,   2,   0);
    bad_start(0,   0,   0);
    bad_start(TB_MAX_W + 1, 8, 0);
    bad_start(255, 8,   0);
    bad_start(3,   8,   1);   // pool needs >= 4
    bad_start(8,   3,   1);
    // a legal frame afterwards must run and clear ERR_CFG
    good = rand_cfg();
    env.run_frame(good);
  endtask
endclass : test_err_cfg

// -----------------------------------------------------------------------------
class test_err_tlast extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_err_tlast"; endfunction

  virtual task body();
    cnn_frame_cfg cfg;
    tlast_mode_e  modes[2] = '{TL_EARLY, TL_MISSING};
    // ERR-04 early TLAST / ERR-07 missing TLAST: ERR_TLAST must be set, the
    // data path is unaffected (frame length comes from IMG_SIZE), and the
    // next good frame clears the sticky error. Each mode with and without
    // pooling and with output back-pressure.
    foreach (modes[m])
      for (int p = 0; p < 2; p++) begin
        cfg = new_cfg();
        cfg.pool_en    = p;
        if (cfg.width  < 4) cfg.width  = 4;
        if (cfg.height < 4) cfg.height = 4;
        cfg.finalize();
        cfg.tlast_mode = modes[m];
        env.sink.ready_pct = (p) ? 40 : 100;
        env.run_frame(cfg);
        env.sink.ready_pct = 100;
        cfg = rand_cfg();
        env.run_frame(cfg);
      end
  endtask
endclass : test_err_tlast

// -----------------------------------------------------------------------------
class test_busy_lock extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_busy_lock"; endfunction

  virtual task body();
    cnn_frame_cfg cfg = new_cfg();
    bit           timed_out;
    bit [31:0]    cnt;

    cfg.width = 32;  cfg.height = 16;
    cfg.finalize();
    env.sink.ready_pct = 20;            // keep the DUT busy for a long time
    env.start_frame(cfg);

    fork
      env.src.send_frame(cfg);
      env.wait_done(cfg, timed_out);
      begin : lock_checks
        env.wait_cycles(20);
        env.apb.rd_check(REG_STATUS, 32'h1, 32'h1, "BUSY");
        // every configuration register is write-protected
        env.apb.wr(REG_IMG_SIZE, 32'h0005_0005, 1'b1);
        env.apb.wr(REG_KERNEL0,  32'hA5A5_A5A5, 1'b1);
        env.apb.wr(REG_KERNEL1,  32'h5A5A_5A5A, 1'b1);
        env.apb.wr(REG_KERNEL2,  32'h0000_0077, 1'b1);
        env.apb.wr(REG_BIAS,     32'h0000_1234, 1'b1);
        env.apb.wr(REG_QUANT,    32'h0000_0011, 1'b1);
        env.apb.wr(REG_CTRL,     32'h0000_0001, 1'b1);   // re-START rejected
        // ...and keeps its value
        env.apb.rd_check(REG_IMG_SIZE, {8'd0, cfg.height, 8'd0, cfg.width}, '1, "LOCK");
        env.apb.rd_check(REG_KERNEL0,  cfg.pack_kernel(0), '1, "LOCK");
        env.apb.rd_check(REG_KERNEL1,  cfg.pack_kernel(4), '1, "LOCK");
        env.apb.rd_check(REG_QUANT,    {27'd0, cfg.shift}, '1, "LOCK");
        // status / counters remain readable, IRQ_STAT still writable
        env.apb.rd(REG_PIX_IN, cnt);
        tb_log::check(cnt > 0 && cnt <= cfg.num_in(), "TEST",
                      $sformatf("PIX_IN_CNT=%0d during frame", cnt));
        env.apb.wr(REG_IRQ_STAT, 32'h0);
      end
    join
    env.finish_frame(cfg, timed_out);
    env.sink.ready_pct = 100;
  endtask
endclass : test_busy_lock

// -----------------------------------------------------------------------------
class test_irq extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_irq"; endfunction

  virtual task body();
    cnn_frame_cfg cfg;
    bit           timed_out;

    // IRQ-01: IRQ_EN=0 -> pin stays low, IRQ_STAT still records the event
    cfg = rand_cfg();
    cfg.irq_en = 0;
    env.start_frame(cfg);
    fork
      env.src.send_frame(cfg);
      env.wait_done(cfg, timed_out);
    join
    tb_log::check(env.apb_vif.irq === 1'b0, "TEST", "IRQ asserted while IRQ_EN=0");
    env.apb.rd_check(REG_IRQ_STAT, 32'h1, 32'h1, "IRQ_STAT pending");

    // IRQ-02: enabling IRQ with a pending event raises the (level) pin
    env.apb.wr(REG_CTRL, 32'h1 << CTRL_IRQ_EN);
    env.wait_cycles(2);
    tb_log::check(env.apb_vif.irq === 1'b1, "TEST", "IRQ not raised after IRQ_EN=1");

    // IRQ-03: W1C clears it (done inside finish_frame -> check_end_of_frame)
    env.finish_frame(cfg, timed_out);

    // normal IRQ-driven frame afterwards
    cfg = rand_cfg();
    env.run_frame(cfg);
  endtask
endclass : test_irq
