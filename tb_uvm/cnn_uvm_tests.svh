//-----------------------------------------------------------------------------
// File        : cnn_uvm_tests.svh
// Description : UVM tests (+UVM_TESTNAME=<name>)
//   cnn_uvm_reg_test    : uvm_reg_hw_reset_seq + uvm_reg_bit_bash_seq on the
//                         RAL model, plus directed CTRL / IRQ_STAT checks
//   cnn_uvm_smoke_test  : 8x8 ramp, identity kernel
//   cnn_uvm_random_test : +NUM_FRAMES random frames with back-pressure
//   cnn_uvm_abort_test  : ABORT mid-frame + checked recovery frames
//-----------------------------------------------------------------------------

class cnn_uvm_base_test extends uvm_test;
  `uvm_component_utils(cnn_uvm_base_test)
  cnn_uvm_env env;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    env = cnn_uvm_env::type_id::create("env", this);
  endfunction

  function int unsigned get_int_arg(string key, int unsigned dflt);
    int unsigned v;
    if ($value$plusargs({key, "=%d"}, v)) return v;
    return dflt;
  endfunction

  task wait_reset();
    wait (env.apb_vif.rst_n === 1'b1);
    repeat (5) @(posedge env.apb_vif.clk);
  endtask

  virtual task body(uvm_phase phase);
  endtask

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait_reset();
    body(phase);
    repeat (50) @(posedge env.apb_vif.clk);
    phase.drop_objection(this);
  endtask

  // Same PASS/FAIL line as the class testbench, for the regression scripts
  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    int n_err = rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL);
    $display(" RESULT: %s", (n_err == 0) ? "*** TEST PASSED ***" : "*** TEST FAILED ***");
  endfunction
endclass : cnn_uvm_base_test

// -----------------------------------------------------------------------------
class cnn_uvm_reg_test extends cnn_uvm_base_test;
  `uvm_component_utils(cnn_uvm_reg_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual task body(uvm_phase phase);
    uvm_reg_hw_reset_seq  rst_seq = uvm_reg_hw_reset_seq::type_id::create("rst_seq");
    uvm_reg_bit_bash_seq  bb_seq  = uvm_reg_bit_bash_seq::type_id::create("bb_seq");
    cnn_reg_directed_vseq v       = cnn_reg_directed_vseq::type_id::create("v");
    rst_seq.model = env.regs;
    rst_seq.start(null);
    bb_seq.model  = env.regs;
    bb_seq.start(null);
    v.env = env;
    v.start(null);
  endtask
endclass : cnn_uvm_reg_test

// -----------------------------------------------------------------------------
class cnn_uvm_smoke_test extends cnn_uvm_base_test;
  `uvm_component_utils(cnn_uvm_smoke_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual task body(uvm_phase phase);
    cnn_frame_vseq v   = cnn_frame_vseq::type_id::create("v");
    cnn_frame_cfg  cfg = new();
    void'(cfg.randomize());
    cfg.width = 8;  cfg.height = 8;  cfg.pool_en = 0;
    cfg.kmode = K_IDENTITY;  cfg.bias = 0;  cfg.shift = 0;  cfg.pattern = P_RAMP;
    cfg.finalize();
    v.env = env;
    v.cfg = cfg;
    v.start(null);
  endtask
endclass : cnn_uvm_smoke_test

// -----------------------------------------------------------------------------
class cnn_uvm_random_test extends cnn_uvm_base_test;
  `uvm_component_utils(cnn_uvm_random_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual task body(uvm_phase phase);
    cnn_random_vseq v = cnn_random_vseq::type_id::create("v");
    v.env      = env;
    v.n_frames = get_int_arg("NUM_FRAMES", 20);
    v.start(null);
  endtask
endclass : cnn_uvm_random_test

// -----------------------------------------------------------------------------
class cnn_uvm_abort_test extends cnn_uvm_base_test;
  `uvm_component_utils(cnn_uvm_abort_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual task body(uvm_phase phase);
    cnn_abort_vseq v = cnn_abort_vseq::type_id::create("v");
    v.env      = env;
    v.n_frames = get_int_arg("NUM_FRAMES", 8);
    v.start(null);
  endtask
endclass : cnn_uvm_abort_test
