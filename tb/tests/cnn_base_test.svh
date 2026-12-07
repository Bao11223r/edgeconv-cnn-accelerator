//-----------------------------------------------------------------------------
// File        : cnn_base_test.svh
// Description : Base class for all tests. A test only overrides body().
//-----------------------------------------------------------------------------
class cnn_base_test;

  string   name = "cnn_base_test";
  cnn_env  env;
  bit      passed;

  function new(cnn_env env);
    this.env = env;
  endfunction

  // Test-specific stimulus
  virtual task body();
  endtask

  // Common flow: start env -> wait reset -> body -> report
  task run();
    tb_log::info("TEST", {"=== start ", name, " ==="});
    env.run();
    env.wait_reset_done();
    body();
    env.wait_cycles(50);
    passed = env.report();
  endtask

  // Helper: randomized frame, fields may still be overridden by the test,
  // which must then call cfg.finalize()
  function cnn_frame_cfg new_cfg();
    cnn_frame_cfg cfg = new();
    if (!cfg.do_randomize()) tb_log::error("TEST", "cfg randomize failed");
    return cfg;
  endfunction

  // Helper: fully random, ready-to-run frame
  function cnn_frame_cfg rand_cfg();
    cnn_frame_cfg cfg = new_cfg();
    cfg.finalize();
    return cfg;
  endfunction

  // Helper: read plusarg with default
  function int unsigned get_int_arg(string key, int unsigned dflt);
    int unsigned v;
    if ($value$plusargs({key, "=%d"}, v)) return v;
    return dflt;
  endfunction

endclass : cnn_base_test
