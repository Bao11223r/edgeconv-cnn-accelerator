//-----------------------------------------------------------------------------
// File        : cnn_coverage.svh
// Description : Functional coverage collector (maps to VPlan section "COV").
//   cg_frame : per-frame configuration & stress knobs
//   cg_pix   : per-output-pixel arithmetic corner (ReLU / saturation)
//   cg_apb   : register access (address x direction x PSLVERR)
//   Compile with +define+NO_COVERAGE for simulators without covergroups.
//-----------------------------------------------------------------------------
class cnn_coverage;

`ifndef NO_COVERAGE
  covergroup cg_frame with function sample(cnn_frame_cfg c, int unsigned ready_pct,
                                           int unsigned idle_pct);
    option.per_instance = 1;
    cp_width : coverpoint c.width {
      bins w_min      = {3};
      bins w_small    = {[4:15]};
      bins w_mid      = {[16:63]};
      bins w_large    = {[64:TB_MAX_W-1]};
      bins w_max      = {TB_MAX_W};
    }
    cp_height : coverpoint c.height {
      bins h_min      = {3};
      bins h_small    = {[4:15]};
      bins h_mid      = {[16:63]};
      bins h_large    = {[64:255]};
    }
    cp_pool   : coverpoint c.pool_en;
    cp_odd    : coverpoint {c.width[0], c.height[0]};   // odd conv size for pool drop
    cp_kmode  : coverpoint c.kmode;
    cp_shift  : coverpoint c.shift {
      bins s_zero = {0};
      bins s_low  = {[1:7]};
      bins s_high = {[8:31]};
    }
    cp_bias   : coverpoint c.bias {
      bins b_neg  = {[-32768:-1]};
      bins b_zero = {0};
      bins b_pos  = {[1:32767]};
    }
    cp_pat    : coverpoint c.pattern;
    cp_tlast  : coverpoint c.tlast_mode;
    cp_ready  : coverpoint ready_pct {
      bins no_bp     = {100};
      bins light_bp  = {[70:99]};
      bins heavy_bp  = {[1:69]};
    }
    cp_idle   : coverpoint idle_pct {
      bins no_gap    = {0};
      bins gaps      = {[1:100]};
    }
    // pooling needs W, H >= 4: the (pool, 3) cells are illegal (ERR_CFG)
    x_pool_w   : cross cp_pool, cp_width  { ignore_bins pool_w3 = binsof(cp_pool) intersect {1} &&
                                                                  binsof(cp_width.w_min); }
    x_pool_h   : cross cp_pool, cp_height { ignore_bins pool_h3 = binsof(cp_pool) intersect {1} &&
                                                                  binsof(cp_height.h_min); }
    x_pool_odd : cross cp_pool, cp_odd;
    x_pool_bp  : cross cp_pool, cp_ready;
  endgroup

  // ABT-xx / RST-01: where a frame was interrupted, and how
  covergroup cg_abort with function sample(abort_phase_e ph, bit by_reset, bit pool,
                                           bit out_blocked);
    option.per_instance = 1;
    cp_phase   : coverpoint ph;
    cp_kind    : coverpoint by_reset { bins abort = {0}; bins reset = {1}; }
    cp_pool    : coverpoint pool;
    cp_blocked : coverpoint out_blocked;      // M_AXIS stalled, FIFO holds data
    x_phase_kind : cross cp_phase, cp_kind;
    x_phase_pool : cross cp_phase, cp_pool;
    x_kind_blk   : cross cp_kind, cp_blocked;
  endgroup

  covergroup cg_pix with function sample(pix_kind_e k);
    option.per_instance = 1;
    cp_kind : coverpoint k;
  endgroup

  covergroup cg_apb with function sample(apb_txn t);
    option.per_instance = 1;
    cp_addr : coverpoint t.addr {
      bins regs[] = {REG_CTRL, REG_STATUS, REG_IMG_SIZE, REG_KERNEL0, REG_KERNEL1,
                     REG_KERNEL2, REG_BIAS, REG_QUANT, REG_IRQ_STAT, REG_PIX_IN,
                     REG_PIX_OUT, REG_VERSION};
      bins unmapped  = {[8'h30:8'hFF]};
      bins misalign  = {8'h01, 8'h02, 8'h03, 8'h05, 8'h0D, 8'h2E};
    }
    cp_dir  : coverpoint t.write;
    cp_err  : coverpoint t.slverr;
    x_addr_dir     : cross cp_addr, cp_dir;
    // impossible cells: a bad address always errors; STATUS, IRQ_STAT, the
    // counters and VERSION are never locked, so they never error
    x_addr_err     : cross cp_addr, cp_err {
      ignore_bins bad_ok   = (binsof(cp_addr.unmapped) || binsof(cp_addr.misalign)) &&
                             binsof(cp_err) intersect {0};
      ignore_bins free_err = binsof(cp_addr.regs) intersect {REG_STATUS, REG_IRQ_STAT, REG_PIX_IN,
                                                             REG_PIX_OUT, REG_VERSION} &&
                             binsof(cp_err) intersect {1};
    }
  endgroup
`endif

  function new();
`ifndef NO_COVERAGE
    cg_frame = new();
    cg_abort = new();
    cg_pix   = new();
    cg_apb   = new();
`endif
  endfunction

  function void sample_frame(cnn_frame_cfg c, int unsigned ready_pct, int unsigned idle_pct);
`ifndef NO_COVERAGE
    cg_frame.sample(c, ready_pct, idle_pct);
`endif
  endfunction

  function void sample_abort(abort_phase_e ph, bit by_reset, bit pool, bit out_blocked);
`ifndef NO_COVERAGE
    cg_abort.sample(ph, by_reset, pool, out_blocked);
`endif
  endfunction

  function void sample_pix(pix_kind_e k);
`ifndef NO_COVERAGE
    cg_pix.sample(k);
`endif
  endfunction

  function void sample_apb(apb_txn t);
`ifndef NO_COVERAGE
    cg_apb.sample(t);
`endif
  endfunction

  // Drain APB monitor mailbox into coverage
  task run_apb(mailbox #(apb_txn) mbx);
    apb_txn t;
    forever begin
      mbx.get(t);
      sample_apb(t);
    end
  endtask

  function void report();
`ifndef NO_COVERAGE
    $display("[COV] cg_frame = %6.2f %%", cg_frame.get_inst_coverage());
    $display("[COV] cg_abort = %6.2f %%", cg_abort.get_inst_coverage());
    $display("[COV] cg_pix   = %6.2f %%", cg_pix.get_inst_coverage());
    $display("[COV] cg_apb   = %6.2f %%", cg_apb.get_inst_coverage());
`else
    $display("[COV] functional coverage disabled (NO_COVERAGE)");
`endif
  endfunction

endclass : cnn_coverage
