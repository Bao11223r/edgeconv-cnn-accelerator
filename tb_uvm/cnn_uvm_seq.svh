//-----------------------------------------------------------------------------
// File        : cnn_uvm_seq.svh
// Description : Virtual sequences. Registers are accessed only through the
//               RAL model (regs.*.write/read), pixels through the AXIS
//               sequencer.
//-----------------------------------------------------------------------------

class cnn_base_vseq extends uvm_sequence;
  `uvm_object_utils(cnn_base_vseq)
  cnn_uvm_env   env;
  cnn_reg_block regs;
  int unsigned  idle_pct = 0;

  function new(string name = "cnn_base_vseq");
    super.new(name);
  endfunction

  task pre_body();
    if (env == null) `uvm_fatal("VSEQ", "env handle not set")
    regs = env.regs;
  endtask

  // ---------------------------------------------------------------------------
  // register helpers
  // ---------------------------------------------------------------------------
  task wr(cnn_reg r, uvm_reg_data_t v, bit exp_err = 0);
    uvm_status_e st;
    r.write(st, v, .parent(this));
    if ((st != UVM_IS_OK) != exp_err)
      `uvm_error("VSEQ", $sformatf("write %s=0x%08h: status %s, PSLVERR expected %0b",
                                   r.get_name(), v, st.name(), exp_err))
  endtask

  task rd(cnn_reg r, output uvm_reg_data_t v);
    uvm_status_e st;
    r.read(st, v, .parent(this));
    if (st != UVM_IS_OK) `uvm_error("VSEQ", {"read error on ", r.get_name()})
  endtask

  task rd_check(cnn_reg r, uvm_reg_data_t exp, uvm_reg_data_t mask, string tag);
    uvm_reg_data_t v;
    rd(r, v);
    if ((v & mask) !== (exp & mask))
      `uvm_error("VSEQ", $sformatf("%s: %s = 0x%08h, expected 0x%08h (mask 0x%08h)",
                                   tag, r.get_name(), v, exp, mask))
  endtask

  function uvm_reg_data_t ctrl_word(cnn_frame_cfg cfg, bit start, bit abort = 0);
    return (uvm_reg_data_t'(abort) << 3) | (uvm_reg_data_t'(cfg.irq_en) << 2) |
           (uvm_reg_data_t'(cfg.pool_en) << 1) | uvm_reg_data_t'(start);
  endfunction

  task program_frame(cnn_frame_cfg cfg);
    wr(regs.img_size, {8'd0, cfg.height, 8'd0, cfg.width});
    wr(regs.kernel0,  cfg.pack_kernel(0));
    wr(regs.kernel1,  cfg.pack_kernel(4));
    wr(regs.kernel2,  {24'd0, cfg.kernel[8]});
    wr(regs.bias,     {{16{cfg.bias[15]}}, cfg.bias});
    wr(regs.quant,    {27'd0, cfg.shift});
  endtask

  function cnn_frame_cfg rand_cfg();
    cnn_frame_cfg cfg = new();
    if (!cfg.randomize()) `uvm_error("VSEQ", "cfg randomize failed")
    cfg.finalize();
    return cfg;
  endfunction

  // ---------------------------------------------------------------------------
  // one checked frame: program -> START -> stream -> wait DONE -> checks
  // ---------------------------------------------------------------------------
  task run_frame(cnn_frame_cfg cfg);
    cnn_axis_frame_seq fseq;
    uvm_reg_data_t     sts;
    int unsigned       limit = (cfg.num_in() + cfg.num_out()) * 40 + 4000;
    bit                timed_out;

    `uvm_info("VSEQ", cfg.sprint(), UVM_MEDIUM)
    program_frame(cfg);
    env.cfg_ap.write(cfg);
    env.cov.sample_frame(cfg, env.sink.ready_pct, idle_pct);
    wr(regs.ctrl, ctrl_word(cfg, 1));

    fseq = cnn_axis_frame_seq::type_id::create("fseq");
    fseq.cfg      = cfg;
    fseq.idle_pct = idle_pct;
    fork
      fseq.start(env.src_sqr);
      begin : wait_done
        fork
          begin
            do rd(regs.status, sts); while (sts[1] !== 1'b1);   // STATUS.DONE
          end
          begin
            repeat (limit) @(posedge env.apb_vif.clk);
            timed_out = 1;
          end
        join_any
        disable fork;
      end
    join
    if (timed_out) begin
      `uvm_error("VSEQ", $sformatf("frame#%0d timeout", cfg.frame_id))
      return;
    end

    rd_check(regs.status,   {27'd0, 1'b0, (cfg.tlast_mode != TL_OK), 1'b0, 1'b1, 1'b0}, 'h1F, "STATUS@done");  // ABORTED,ERR_TLAST,ERR_CFG,DONE,BUSY
    rd_check(regs.pix_in,   cfg.num_in(),  '1, "PIX_IN");
    rd_check(regs.pix_out,  cfg.num_out(), '1, "PIX_OUT");
    rd_check(regs.irq_stat, 1, 1, "IRQ_STAT@done");
    if (cfg.irq_en && env.apb_vif.irq !== 1'b1) `uvm_error("VSEQ", "IRQ not asserted")
    wr(regs.irq_stat, 1);                                         // W1C
    rd_check(regs.irq_stat, 0, 1, "IRQ_STAT@w1c");

    // every expected beat must have been compared
    for (int n = 0; n < 10000 && env.scb.pending() != 0; n++) @(posedge env.apb_vif.clk);
    if (env.scb.pending() != 0) `uvm_error("VSEQ", "scoreboard not drained")
  endtask
endclass : cnn_base_vseq

// -----------------------------------------------------------------------------
// One given frame
class cnn_frame_vseq extends cnn_base_vseq;
  `uvm_object_utils(cnn_frame_vseq)
  cnn_frame_cfg cfg;
  function new(string name = "cnn_frame_vseq");
    super.new(name);
  endfunction
  task body();
    run_frame(cfg);
  endtask
endclass : cnn_frame_vseq

// -----------------------------------------------------------------------------
// Directed register checks the built-in RAL sequences do not cover
class cnn_reg_directed_vseq extends cnn_base_vseq;
  `uvm_object_utils(cnn_reg_directed_vseq)
  function new(string name = "cnn_reg_directed_vseq");
    super.new(name);
  endfunction
  task body();
    uvm_reg_data_t d;
    wr(regs.ctrl, 'h6);
    rd_check(regs.ctrl, 'h6, 'hF, "CTRL POOL/IRQ rw, START/ABORT read 0");
    wr(regs.ctrl, 'h8);                                   // ABORT while idle: no-op
    rd_check(regs.status, 0, 'h1F, "STATUS after ABORT@idle");
    wr(regs.ctrl, 'h0);
    wr(regs.irq_stat, 0);
    rd_check(regs.irq_stat, 0, 1, "IRQ_STAT w0");
    rd(regs.version, d);
    `uvm_info("VSEQ", $sformatf("VERSION = 0x%08h", d), UVM_LOW)
  endtask
endclass : cnn_reg_directed_vseq

// -----------------------------------------------------------------------------
// N random frames, random back-pressure and input gaps per frame
class cnn_random_vseq extends cnn_base_vseq;
  `uvm_object_utils(cnn_random_vseq)
  int unsigned n_frames = 20;

  function new(string name = "cnn_random_vseq");
    super.new(name);
  endfunction

  task body();
    repeat (n_frames) begin
      cnn_frame_cfg cfg = rand_cfg();
      int unsigned r = $urandom_range(0, 99);
      env.sink.ready_pct = (r < 50) ? 100 : (r < 80) ? $urandom_range(70, 99) : $urandom_range(10, 69);
      idle_pct           = $urandom_range(0, 1) ? 0 : $urandom_range(5, 50);
      cfg.irq_en         = $urandom_range(0, 3) != 0;
      run_frame(cfg);
    end
    env.sink.ready_pct = 100;
  endtask
endclass : cnn_random_vseq

// -----------------------------------------------------------------------------
// ABORT in the middle of the input, check, then a checked recovery frame
class cnn_abort_vseq extends cnn_base_vseq;
  `uvm_object_utils(cnn_abort_vseq)
  int unsigned n_frames = 8;

  function new(string name = "cnn_abort_vseq");
    super.new(name);
  endfunction

  task body();
    repeat (n_frames) begin
      cnn_frame_cfg      cfg = rand_cfg();
      cnn_axis_frame_seq fseq;
      int unsigned       k = $urandom_range(0, cfg.num_in() - 1);
      uvm_reg_data_t     n_in;

      env.scb.enable     = 0;                         // not checked beat by beat
      env.sink.ready_pct = $urandom_range(0, 1) ? 100 : $urandom_range(0, 40);
      program_frame(cfg);
      wr(regs.ctrl, ctrl_word(cfg, 1));
      fseq = cnn_axis_frame_seq::type_id::create("fseq");
      fseq.cfg = cfg;
      fork begin
        fork fseq.start(env.src_sqr); join_none
        fork
          wait (env.in_mon.beat_idx >= k);
          repeat (20000) @(posedge env.apb_vif.clk);
        join_any
        wr(regs.ctrl, ctrl_word(cfg, 0, 1));          // ABORT
        disable fork;
      end join
      env.src_drv.drop_beat();                          // drop the beat in progress
      env.src_sqr.stop_sequences();
      env.src_drv.release_hold();
      repeat (3) @(posedge env.apb_vif.clk);

      rd_check(regs.status, 'h10, 'h17, "STATUS@abort");
      if (env.s_vif.tready !== 1'b0 || env.m_vif.tvalid !== 1'b0)
        `uvm_error("VSEQ", "streams not quiet after ABORT")
      rd(regs.pix_in, n_in);
      `uvm_info("VSEQ", $sformatf("aborted after %0d/%0d input pixels", n_in, cfg.num_in()), UVM_LOW)
      env.cov.sample_abort(n_in == 0 ? PH_NO_INPUT : (n_in < cfg.num_in() ? PH_MID_INPUT : PH_ALL_INPUT),
                           0, cfg.pool_en, env.sink.ready_pct < 100);
      env.sink.ready_pct = 100;
      env.scb.drop_frame();
      env.in_mon.beat_idx  = 0;
      env.out_mon.beat_idx = 0;
      env.scb.enable = 1;
      run_frame(rand_cfg());                          // recovery, fully checked
    end
  endtask
endclass : cnn_abort_vseq
