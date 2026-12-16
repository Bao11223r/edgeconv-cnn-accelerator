//-----------------------------------------------------------------------------
// File        : cnn_env.svh
// Description : Verification environment. Builds and connects all
//               components and offers frame-level API to the tests.
//
//        +-------------- cnn_env ----------------------------------+
//        | apb_master ---> DUT APB      apb_monitor --> coverage   |
//        | axis_src_driver -> S_AXIS -> in_mon --> ref_model ---+  |
//        | axis_sink_driver -> M_AXIS -> out_mon --------> scoreboard
//        +---------------------------------------------------------+
//-----------------------------------------------------------------------------
class cnn_env;

  // virtual interfaces
  virtual apb_if       apb_vif;
  virtual axis_if #(8) s_vif;
  virtual axis_if #(8) m_vif;
  virtual rst_if       rst_vif;

  // components
  apb_master        apb;
  apb_monitor       apb_mon;
  axis_src_driver   src;
  axis_sink_driver  sink;
  axis_monitor      in_mon;
  axis_monitor      out_mon;
  cnn_ref_model     ref_m;
  cnn_scoreboard    scb;
  cnn_coverage      cov;

  int unsigned      n_frames;
  int unsigned      timeout_factor = 40;   // cycles per pixel before timeout

  // ---------------------------------------------------------------------------
  // Build + connect
  // ---------------------------------------------------------------------------
  function new(virtual apb_if apb_vif, virtual axis_if #(8) s_vif,
               virtual axis_if #(8) m_vif, virtual rst_if rst_vif);
    this.apb_vif = apb_vif;
    this.s_vif   = s_vif;
    this.m_vif   = m_vif;
    this.rst_vif = rst_vif;

    apb     = new(apb_vif);
    apb_mon = new(apb_vif);
    src     = new(s_vif);
    sink    = new(m_vif);
    in_mon  = new("IN_MON",  s_vif);
    out_mon = new("OUT_MON", m_vif);
    ref_m   = new();
    scb     = new();
    cov     = new();

    // connections (mailbox sharing = analysis ports)
    ref_m.in_mbx = in_mon.ap;
    ref_m.cov    = cov;
    scb.exp_mbx  = ref_m.exp_mbx;
    scb.act_mbx  = out_mon.ap;
  endfunction

  // ---------------------------------------------------------------------------
  // Run-phase: start all forever threads
  // ---------------------------------------------------------------------------
  task run();
    apb.reset_bus();
    src.reset_bus();
    sink.reset_bus();
    fork
      apb_mon.run();
      in_mon.run();
      out_mon.run();
      sink.run();
      ref_m.run();
      scb.run();
      cov.run_apb(apb_mon.ap);
    join_none
  endtask

  task wait_reset_done();
    wait (apb_vif.rst_n === 1'b1);
    repeat (5) @(posedge apb_vif.clk);
  endtask

  task wait_cycles(int unsigned n);
    repeat (n) @(posedge apb_vif.clk);
  endtask

  // ---------------------------------------------------------------------------
  // Frame-level API
  // ---------------------------------------------------------------------------
  task program_frame(cnn_frame_cfg cfg, bit exp_err = 0);
    apb.wr(REG_IMG_SIZE, {8'd0, cfg.height, 8'd0, cfg.width}, exp_err);
    apb.wr(REG_KERNEL0,  cfg.pack_kernel(0), exp_err);
    apb.wr(REG_KERNEL1,  cfg.pack_kernel(4), exp_err);
    apb.wr(REG_KERNEL2,  {24'd0, cfg.kernel[8]}, exp_err);
    apb.wr(REG_BIAS,     {{16{cfg.bias[15]}}, cfg.bias}, exp_err);
    apb.wr(REG_QUANT,    {27'd0, cfg.shift}, exp_err);
  endtask

  function bit [31:0] ctrl_word(cnn_frame_cfg cfg, bit start);
    bit [31:0] v = '0;
    v[CTRL_START]   = start;
    v[CTRL_POOL_EN] = cfg.pool_en;
    v[CTRL_IRQ_EN]  = cfg.irq_en;
    return v;
  endfunction

  // Wait for end of frame: IRQ if enabled, otherwise poll STATUS.DONE
  task wait_done(cnn_frame_cfg cfg, output bit timed_out);
    int unsigned limit = (cfg.num_in() + cfg.num_out()) * timeout_factor + 2000;
    bit [31:0]   sts;
    bit          done = 0;
    timed_out = 0;
    fork
      begin : wait_thread
        if (cfg.irq_en) begin
          wait (apb_vif.irq === 1'b1);
        end else begin
          do begin
            apb.rd(REG_STATUS, sts);
            done = sts[STS_DONE];
          end while (!done);
        end
      end
      begin : timer_thread
        wait_cycles(limit);
        timed_out = 1;
      end
    join_any
    disable fork;
  endtask

  // Frame start: reset monitors, sample coverage, program registers,
  // hand the configuration to the reference model and write START.
  task start_frame(cnn_frame_cfg cfg);
    tb_log::info("ENV", {"run ", cfg.sprint()});
    in_mon.new_frame();
    out_mon.new_frame();
    cov.sample_frame(cfg, sink.ready_pct, src.idle_pct);
    program_frame(cfg);
    ref_m.cfg_mbx.put(cfg);
    apb.wr(REG_CTRL, ctrl_word(cfg, 1));
  endtask

  // Frame end: status / counters / IRQ checks and scoreboard drain
  task finish_frame(cnn_frame_cfg cfg, bit timed_out);
    if (timed_out) begin
      tb_log::error("ENV", $sformatf("frame#%0d TIMEOUT waiting for DONE", cfg.frame_id));
      return;
    end
    check_end_of_frame(cfg);
    drain_scoreboard();
    n_frames++;
  endtask

  // Complete frame: program -> start -> stream -> wait -> self-check status
  task run_frame(cnn_frame_cfg cfg);
    bit timed_out;
    start_frame(cfg);
    fork
      src.send_frame(cfg);
      wait_done(cfg, timed_out);
    join
    finish_frame(cfg, timed_out);
  endtask

  // Status, counters and interrupt clear after a frame
  task check_end_of_frame(cnn_frame_cfg cfg);
    bit [31:0] exp_sts = '0;
    exp_sts[STS_DONE]      = 1'b1;
    exp_sts[STS_ERR_TLAST] = (cfg.tlast_mode != TL_OK);
    apb.rd_check(REG_STATUS,  exp_sts, 32'h1F, "STATUS@done");
    apb.rd_check(REG_PIX_IN,  cfg.num_in(),  '1, "PIX_IN_CNT");
    apb.rd_check(REG_PIX_OUT, cfg.num_out(), '1, "PIX_OUT_CNT");
    apb.rd_check(REG_IRQ_STAT, 32'h1, 32'h1, "IRQ_STAT@done");
    if (cfg.irq_en)
      tb_log::check(apb_vif.irq === 1'b1, "ENV", "IRQ not asserted at end of frame");
    apb.wr(REG_IRQ_STAT, 32'h1);                         // W1C
    apb.rd_check(REG_IRQ_STAT, 32'h0, 32'h1, "IRQ_STAT@w1c");
    wait_cycles(1);
    tb_log::check(apb_vif.irq === 1'b0, "ENV", "IRQ still asserted after W1C");
  endtask

  // ---------------------------------------------------------------------------
  // Interrupted frames: ABORT (ABT-xx) and reset in the middle of a frame (RST-01)
  // ---------------------------------------------------------------------------
  // Frames that are interrupted are not checked beat by beat: the monitors
  // are muted, so the reference model and scoreboard never see them. What
  // matters is the DUT state afterwards and that the NEXT frame is correct
  // (a pixel left in the pipeline or the FIFO shows up as a mismatch there).
  function void set_checking(bit on);
    in_mon.mute  = !on;
    out_mon.mute = !on;
  endfunction

  task start_unchecked(cnn_frame_cfg cfg);
    tb_log::info("ENV", {"run (interrupted) ", cfg.sprint()});
    set_checking(0);
    in_mon.new_frame();
    out_mon.new_frame();
    program_frame(cfg);
    apb.wr(REG_CTRL, ctrl_word(cfg, 1));
  endtask

  // Stream the frame until at least `in_beats` pixels were accepted (or
  // `max_cycles` passed), then run `action` while the source is still
  // driving: 0 = ABORT through APB, 1 = reset pulse. The source is stopped
  // afterwards and the bus returned to idle.
  task interrupt_frame(cnn_frame_cfg cfg, int unsigned in_beats, bit use_reset,
                       output int unsigned n_in_seen, output bit out_blocked,
                       input int unsigned max_cycles = 20000);
    fork begin : isolate
      fork
        if (in_beats != 0) src.send_frame(cfg);
      join_none
      fork
        wait (in_mon.beat_idx >= in_beats);   // a variable, so the wait re-evaluates
        wait_cycles(max_cycles);
      join_any
      n_in_seen   = in_mon.frame_beats();
      out_blocked = (m_vif.tvalid === 1'b1) && (m_vif.tready !== 1'b1);
      if (use_reset) rst_vif.pulse($urandom_range(1, 8));
      else           apb.wr(REG_CTRL, ctrl_word(cfg, 0) | (32'h1 << CTRL_ABORT));
      disable fork;
    end join
    src.idle_bus();
  endtask

  function abort_phase_e phase_of(cnn_frame_cfg cfg, int unsigned n_in);
    if (n_in == 0)            return PH_NO_INPUT;
    if (n_in < cfg.num_in())  return PH_MID_INPUT;
    return PH_ALL_INPUT;
  endfunction

  // State after ABORT: idle, flushed, ABORTED set, no DONE / IRQ, config kept
  task check_aborted(cnn_frame_cfg cfg, output abort_phase_e ph);
    bit [31:0] n_in;
    wait_cycles(2);
    apb.rd_check(REG_STATUS, 32'h1 << STS_ABORTED, 32'h17, "STATUS@abort");
    tb_log::check(s_vif.tready === 1'b0, "ENV", "S_AXIS TREADY high after ABORT");
    tb_log::check(m_vif.tvalid === 1'b0, "ENV", "M_AXIS TVALID high after ABORT (FIFO not flushed)");
    tb_log::check(apb_vif.irq  === 1'b0, "ENV", "IRQ raised by ABORT");
    apb.rd_check(REG_IRQ_STAT, 32'h0, 32'h1, "IRQ_STAT@abort");
    apb.rd_check(REG_CTRL, ctrl_word(cfg, 0), 32'hF, "CTRL kept@abort");
    apb.rd_check(REG_IMG_SIZE, {8'd0, cfg.height, 8'd0, cfg.width}, '1, "IMG_SIZE kept@abort");
    apb.rd(REG_PIX_IN, n_in);
    tb_log::check(n_in <= cfg.num_in(), "ENV", $sformatf("PIX_IN_CNT=%0d after ABORT", n_in));
    ph = phase_of(cfg, n_in);
    tb_log::info("ENV", $sformatf("aborted after %0d/%0d input pixels (%s)",
                                  n_in, cfg.num_in(), ph.name()));
  endtask

  // State after a reset in the middle of a frame: every register at reset value
  task check_after_reset();
    wait_cycles(3);
    apb.rd_check(REG_CTRL,     32'h0, '1, "CTRL@rst");
    apb.rd_check(REG_STATUS,   32'h0, '1, "STATUS@rst");
    apb.rd_check(REG_IMG_SIZE, 32'h0, '1, "IMG_SIZE@rst");
    apb.rd_check(REG_KERNEL0,  32'h0, '1, "KERNEL0@rst");
    apb.rd_check(REG_BIAS,     32'h0, '1, "BIAS@rst");
    apb.rd_check(REG_QUANT,    32'h0, '1, "QUANT@rst");
    apb.rd_check(REG_IRQ_STAT, 32'h0, '1, "IRQ_STAT@rst");
    apb.rd_check(REG_PIX_IN,   32'h0, '1, "PIX_IN@rst");
    apb.rd_check(REG_PIX_OUT,  32'h0, '1, "PIX_OUT@rst");
    tb_log::check(s_vif.tready === 1'b0, "ENV", "S_AXIS TREADY high after reset");
    tb_log::check(m_vif.tvalid === 1'b0, "ENV", "M_AXIS TVALID high after reset");
    tb_log::check(apb_vif.irq  === 1'b0, "ENV", "IRQ high after reset");
  endtask

  task drain_scoreboard(int unsigned max_cycles = 10000);
    int unsigned n = 0;
    while (scb.pending() != 0 && n < max_cycles) begin
      wait_cycles(1);
      n++;
    end
    if (scb.pending() != 0)
      tb_log::error("ENV", $sformatf("scoreboard not drained: %0d beats pending",
                                     scb.pending()));
  endtask

  // ---------------------------------------------------------------------------
  // Final report
  // ---------------------------------------------------------------------------
  function bit report();
    bit pass;
    $display("");
    $display("==================== TEST SUMMARY ====================");
    $display(" frames run          : %0d", n_frames);
    $display(" input beats  (S_AXIS): %0d  stall cycles: %0d", in_mon.n_beats, in_mon.n_stall);
    $display(" output beats (M_AXIS): %0d  stall cycles: %0d", out_mon.n_beats, out_mon.n_stall);
    $display(" APB transfers        : %0d", apb_mon.n_txn);
    scb.report();
    cov.report();
    pass = (tb_log::n_err == 0) && (scb.n_mismatch == 0) && (scb.pending() == 0);
    $display(" errors: %0d   warnings: %0d", tb_log::n_err, tb_log::n_warn);
    $display(" RESULT: %s", pass ? "*** TEST PASSED ***" : "*** TEST FAILED ***");
    $display("======================================================");
    return pass;
  endfunction

endclass : cnn_env
