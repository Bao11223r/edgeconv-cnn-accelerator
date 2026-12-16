//-----------------------------------------------------------------------------
// File        : test_robust.svh
// Description : Robustness and performance tests (VPlan ABT-xx, RST-xx, PERF-xx)
//   test_abort           : CTRL.ABORT before / during / after the input of a
//                          frame, with and without back-pressure; the next
//                          frame must be bit-exact                 (ABT-01..06)
//   test_reset_mid_frame : asynchronous reset in the middle of a frame,
//                          registers back to reset values, next frame
//                          bit-exact                               (RST-01, RST-02)
//   test_throughput      : no back-pressure, no gaps -> 1 pixel / clock on
//                          S_AXIS and fixed latency to M_AXIS      (PERF-01, PERF-02)
//-----------------------------------------------------------------------------

// -----------------------------------------------------------------------------
// Shared helpers for interrupted frames
// -----------------------------------------------------------------------------
class cnn_interrupt_test extends cnn_base_test;
  function new(cnn_env env); super.new(env); endfunction

  // Small frame whose whole output fits in the FIFO: with M_AXIS blocked,
  // every input pixel is accepted while all results stay queued.
  function cnn_frame_cfg small_cfg(bit pool);
    cnn_frame_cfg cfg = new_cfg();
    cfg.pool_en = pool;
    if (pool) begin cfg.width = $urandom_range(4, 7); cfg.height = $urandom_range(4, 5); end
    else      begin cfg.width = $urandom_range(3, 5); cfg.height = $urandom_range(3, 4); end
    cfg.finalize();
    return cfg;
  endfunction

  // Interrupt one frame at the requested phase, check the DUT state, then
  // run a fully checked recovery frame.
  task interrupt_and_recover(abort_phase_e want, bit by_reset, bit pool);
    cnn_frame_cfg cfg, nxt;
    abort_phase_e ph;
    int unsigned  k, n_in;
    bit           blocked;
    int unsigned  saved_ready = env.sink.ready_pct;

    case (want)
      PH_NO_INPUT : begin
        cfg = new_cfg();
        cfg.pool_en = pool;
        if (cfg.width  < 4) cfg.width  = 4;
        if (cfg.height < 4) cfg.height = 4;
        cfg.finalize();
        k = 0;
      end
      PH_MID_INPUT: begin
        cfg = new_cfg();
        cfg.pool_en = pool;
        if (cfg.width  < 6) cfg.width  = 6;
        if (cfg.height < 6) cfg.height = 6;
        cfg.finalize();
        k = $urandom_range(1, cfg.num_in() - 1);
        env.sink.ready_pct = ($urandom_range(0, 1)) ? 100 : $urandom_range(5, 60);
      end
      default: begin                                        // PH_ALL_INPUT
        cfg = small_cfg(pool);
        k = cfg.num_in();
        env.sink.ready_pct = 0;                              // hold results in the FIFO
      end
    endcase

    env.start_unchecked(cfg);
    env.interrupt_frame(cfg, k, by_reset, n_in, blocked);
    env.sink.ready_pct = saved_ready;

    if (by_reset) begin
      ph = env.phase_of(cfg, n_in);
      tb_log::info("TEST", $sformatf("reset after %0d/%0d input pixels (%s)",
                                     n_in, cfg.num_in(), ph.name()));
      env.check_after_reset();
    end else begin
      env.check_aborted(cfg, ph);
    end
    if (ph != want)
      tb_log::warn("TEST", $sformatf("wanted phase %s, got %s", want.name(), ph.name()));
    env.cov.sample_abort(ph, by_reset, cfg.pool_en, blocked);

    // recovery: a normal, fully checked frame (also clears STATUS.ABORTED)
    env.set_checking(1);
    nxt = rand_cfg();
    env.run_frame(nxt);
  endtask
endclass : cnn_interrupt_test

// -----------------------------------------------------------------------------
class test_abort extends cnn_interrupt_test;
  function new(cnn_env env); super.new(env); name = "test_abort"; endfunction

  virtual task body();
    cnn_frame_cfg cfg;
    abort_phase_e ph;
    bit           timed_out;

    // ABT-01: ABORT while IDLE is a no-op (no PSLVERR, ABORTED stays 0),
    //         and ABORT together with START does not start a frame
    env.apb.wr(REG_CTRL, 32'h1 << CTRL_ABORT);
    env.apb.wr(REG_CTRL, (32'h1 << CTRL_ABORT) | (32'h1 << CTRL_START));
    env.wait_cycles(3);
    env.apb.rd_check(REG_STATUS, 32'h0, 32'h1F, "ABORT@idle");
    tb_log::check(env.s_vif.tready === 1'b0, "TEST", "ABORT+START started a frame");

    // ABT-02..04: every phase x pool on/off
    for (int p = 0; p < 2; p++) begin
      interrupt_and_recover(PH_NO_INPUT,  0, p);
      interrupt_and_recover(PH_MID_INPUT, 0, p);
      interrupt_and_recover(PH_ALL_INPUT, 0, p);
    end

    // ABT-05: while BUSY, a CTRL write with ABORT=1 does not change POOL_EN /
    //         IRQ_EN and START in the same write is ignored
    cfg = new_cfg();
    cfg.width = 32;  cfg.height = 16;  cfg.pool_en = 1;  cfg.irq_en = 1;
    cfg.finalize();
    env.sink.ready_pct = 10;
    env.start_unchecked(cfg);
    fork begin : isolate
      fork env.src.send_frame(cfg); join_none
      env.wait_cycles(40);
      env.apb.wr(REG_CTRL, (32'h1 << CTRL_ABORT) | (32'h1 << CTRL_START));   // POOL/IRQ = 0
      disable fork;
    end join
    env.src.idle_bus();
    env.sink.ready_pct = 100;
    env.check_aborted(cfg, ph);                 // CTRL readback must still show POOL/IRQ = 1
    env.cov.sample_abort(ph, 0, 1, 1);
    env.set_checking(1);
    env.run_frame(rand_cfg());

    // ABT-06: random aborts (phase, size, back-pressure)
    repeat (get_int_arg("NUM_FRAMES", 10)) begin
      abort_phase_e w = abort_phase_e'($urandom_range(0, 2));
      interrupt_and_recover(w, 0, $urandom_range(0, 1));
    end
  endtask
endclass : test_abort

// -----------------------------------------------------------------------------
class test_reset_mid_frame extends cnn_interrupt_test;
  function new(cnn_env env); super.new(env); name = "test_reset_mid_frame"; endfunction

  virtual task body();
    // a normal frame first, so that the configuration registers are non-zero
    env.run_frame(rand_cfg());
    for (int p = 0; p < 2; p++) begin
      interrupt_and_recover(PH_NO_INPUT,  1, p);
      interrupt_and_recover(PH_MID_INPUT, 1, p);
      interrupt_and_recover(PH_ALL_INPUT, 1, p);
    end
    repeat (get_int_arg("NUM_FRAMES", 6)) begin
      abort_phase_e w = abort_phase_e'($urandom_range(0, 2));
      interrupt_and_recover(w, 1, $urandom_range(0, 1));
    end
  endtask
endclass : test_reset_mid_frame

// -----------------------------------------------------------------------------
class test_throughput extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_throughput"; endfunction

  localparam longint LAT_IN_OUT = 7;   // last input handshake -> last output handshake (signed compare)

  task one(int unsigned w, int unsigned h, bit pool);
    cnn_frame_cfg    cfg = new_cfg();
    longint          in_span, out_gap;      // signed: with pooling the last
                                            // output can precede the last input
    cfg.width = w;  cfg.height = h;  cfg.pool_en = pool;
    cfg.finalize();
    env.run_frame(cfg);

    in_span = longint'(env.in_mon.last_cyc) - longint'(env.in_mon.first_cyc) + 1;
    out_gap = longint'(env.out_mon.last_cyc) - longint'(env.in_mon.last_cyc);
    tb_log::info("PERF", $sformatf("%0dx%0d pool=%0b: %0d pixels in %0d cycles (%.3f pix/clk), last out %0d cycles after last in",
                                   w, h, pool, cfg.num_in(), in_span,
                                   real'(cfg.num_in()) / real'(in_span), out_gap));
    // PERF-01: S_AXIS accepts one pixel every clock for the whole frame
    tb_log::check(in_span == cfg.num_in(), "PERF",
                  $sformatf("input took %0d cycles for %0d pixels", in_span, cfg.num_in()));
    // PERF-02: fixed pipeline latency. When the last input pixel produces the
    //          last output, it leaves exactly LAT_IN_OUT cycles later;
    //          with pooling and odd conv sizes the last output is earlier.
    if (!pool || (cfg.conv_w() % 2 == 0 && cfg.conv_h() % 2 == 0))
      tb_log::check(out_gap == LAT_IN_OUT, "PERF",
                    $sformatf("last-in -> last-out = %0d cycles, expected %0d", out_gap, LAT_IN_OUT));
    else
      tb_log::check(out_gap <= LAT_IN_OUT, "PERF",
                    $sformatf("last-in -> last-out = %0d cycles, expected <= %0d", out_gap, LAT_IN_OUT));
  endtask

  virtual task body();
    env.sink.ready_pct = 100;
    env.src.idle_pct   = 0;
    one(8,        8,   0);
    one(8,        8,   1);
    one(TB_MAX_W, 16,  0);
    one(TB_MAX_W, 16,  1);
    one(9,        11,  1);    // odd conv sizes with pooling
    one(TB_MAX_W, 128, 0);
  endtask
endclass : test_throughput
