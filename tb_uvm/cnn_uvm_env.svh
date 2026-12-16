//-----------------------------------------------------------------------------
// File        : cnn_uvm_env.svh
// Description : Scoreboard and environment.
//   The scoreboard reuses the untimed golden model of the class testbench
//   (cnn_ref_model) so both environments check against the same spec model.
//-----------------------------------------------------------------------------

`uvm_analysis_imp_decl(_cfg)
`uvm_analysis_imp_decl(_in)
`uvm_analysis_imp_decl(_out)

class cnn_uvm_scoreboard extends uvm_component;
  `uvm_component_utils(cnn_uvm_scoreboard)

  uvm_analysis_imp_cfg #(cnn_frame_cfg, cnn_uvm_scoreboard) cfg_imp;
  uvm_analysis_imp_in  #(axis_beat,     cnn_uvm_scoreboard) in_imp;
  uvm_analysis_imp_out #(axis_beat,     cnn_uvm_scoreboard) out_imp;

  cnn_ref_model  ref_m;
  cnn_frame_cfg  cfg_q[$];
  bit [7:0]      img[$];
  axis_beat      exp_q[$], act_q[$];
  bit            enable = 1;        // 0 while a frame is aborted / reset
  int unsigned   n_match, n_mismatch, n_frames;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cfg_imp = new("cfg_imp", this);
    in_imp  = new("in_imp",  this);
    out_imp = new("out_imp", this);
    ref_m   = new();
  endfunction

  function void write_cfg(cnn_frame_cfg c);
    cfg_q.push_back(c);
  endfunction

  function void write_in(axis_beat b);
    axis_beat q[$];
    if (!enable) return;
    img.push_back(b.data);
    if (cfg_q.size() != 0 && img.size() == cfg_q[0].num_in()) begin
      ref_m.compute(cfg_q[0], img, q);
      foreach (q[i]) exp_q.push_back(q[i]);
      void'(cfg_q.pop_front());
      img.delete();
      n_frames++;
      compare();
    end
  endfunction

  function void write_out(axis_beat b);
    if (!enable) return;
    act_q.push_back(b);
    compare();
  endfunction

  local function void compare();
    while (exp_q.size() != 0 && act_q.size() != 0) begin
      axis_beat e = exp_q.pop_front();
      axis_beat a = act_q.pop_front();
      if (a.data === e.data && a.last === e.last) n_match++;
      else begin
        n_mismatch++;
        `uvm_error("SCB", $sformatf("out[%0d] act data=0x%02h last=%0b | exp data=0x%02h last=%0b",
                                    e.idx, a.data, a.last, e.data, e.last))
      end
    end
  endfunction

  function int unsigned pending();
    return exp_q.size() + act_q.size() + cfg_q.size();
  endfunction

  // Forget the interrupted frame (ABORT / reset)
  function void drop_frame();
    cfg_q.delete(); img.delete(); exp_q.delete(); act_q.delete();
  endfunction

  function void check_phase(uvm_phase phase);
    if (pending() != 0)
      `uvm_error("SCB", $sformatf("end of test with %0d exp / %0d act beats, %0d frames pending",
                                  exp_q.size(), act_q.size(), cfg_q.size()))
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SCB", $sformatf("frames=%0d matched=%0d mismatched=%0d",
                               n_frames, n_match, n_mismatch), UVM_NONE)
  endfunction
endclass : cnn_uvm_scoreboard

// -----------------------------------------------------------------------------
// APB transfers -> cg_apb of the shared coverage collector
class cnn_apb_cov_sub extends uvm_subscriber #(cnn_apb_item);
  `uvm_component_utils(cnn_apb_cov_sub)
  cnn_coverage cov;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void write(cnn_apb_item t);
    apb_txn x = new();
    x.addr = t.addr;  x.write = t.write;  x.data = t.data;  x.slverr = t.slverr;
    if (cov != null) cov.sample_apb(x);
  endfunction
endclass : cnn_apb_cov_sub

// -----------------------------------------------------------------------------
class cnn_uvm_env extends uvm_env;
  `uvm_component_utils(cnn_uvm_env)

  cnn_apb_agent                       apb;
  uvm_sequencer #(cnn_axis_item)      src_sqr;
  cnn_axis_src_driver                 src_drv;
  cnn_axis_sink                       sink;
  cnn_axis_monitor                    in_mon, out_mon;
  cnn_uvm_scoreboard                  scb;
  cnn_reg_block                       regs;
  cnn_reg_adapter                     adapter;
  uvm_reg_predictor #(cnn_apb_item)   predictor;
  cnn_coverage                        cov;          // same covergroups as the class TB
  cnn_apb_cov_sub                     apb_cov;
  uvm_analysis_port #(cnn_frame_cfg)  cfg_ap;
  virtual apb_if                      apb_vif;
  virtual axis_if #(8)                s_vif, m_vif;
  virtual rst_if                      rst_vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    apb     = cnn_apb_agent::type_id::create("apb", this);
    src_sqr = uvm_sequencer #(cnn_axis_item)::type_id::create("src_sqr", this);
    src_drv = cnn_axis_src_driver::type_id::create("src_drv", this);
    sink    = cnn_axis_sink::type_id::create("sink", this);
    in_mon  = cnn_axis_monitor::type_id::create("in_mon", this);
    out_mon = cnn_axis_monitor::type_id::create("out_mon", this);
    out_mon.vif_name = "m_vif";
    scb     = cnn_uvm_scoreboard::type_id::create("scb", this);
    cfg_ap  = new("cfg_ap", this);
    cov     = new();
    apb_cov = cnn_apb_cov_sub::type_id::create("apb_cov", this);
    apb_cov.cov = cov;

    regs = cnn_reg_block::type_id::create("regs");
    regs.build();
    adapter   = cnn_reg_adapter::type_id::create("adapter");
    predictor = uvm_reg_predictor #(cnn_apb_item)::type_id::create("predictor", this);

    if (!uvm_config_db #(virtual apb_if)::get(this, "", "apb_vif", apb_vif) ||
        !uvm_config_db #(virtual axis_if #(8))::get(this, "", "s_vif", s_vif) ||
        !uvm_config_db #(virtual axis_if #(8))::get(this, "", "m_vif", m_vif) ||
        !uvm_config_db #(virtual rst_if)::get(this, "", "rst_vif", rst_vif))
      `uvm_fatal("NOVIF", "virtual interfaces not set")
  endfunction

  function void connect_phase(uvm_phase phase);
    src_drv.seq_item_port.connect(src_sqr.seq_item_export);
    in_mon.ap.connect(scb.in_imp);
    out_mon.ap.connect(scb.out_imp);
    cfg_ap.connect(scb.cfg_imp);
    scb.ref_m.cov = cov;                                  // per-pixel ReLU/saturation coverage
    // explicit prediction from the bus monitor
    regs.default_map.set_sequencer(apb.sqr, adapter);
    regs.default_map.set_auto_predict(0);
    predictor.map     = regs.default_map;
    predictor.adapter = adapter;
    apb.mon.ap.connect(predictor.bus_in);
    apb.mon.ap.connect(apb_cov.analysis_export);
  endfunction

  function void report_phase(uvm_phase phase);
    cov.report();
  endfunction
endclass : cnn_uvm_env
