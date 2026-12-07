//-----------------------------------------------------------------------------
// File        : test_stress.svh
// Description : Flow-control and random regression tests (VPlan FLOW-xx, RND-xx)
//   test_backpressure : M_AXIS TREADY throttling x S_AXIS TVALID gaps  (FLOW-01..03)
//   test_back2back    : consecutive frames, polling mode (no IRQ)      (FLOW-04)
//   test_random       : fully constrained-random regression            (RND-01)
//-----------------------------------------------------------------------------

// -----------------------------------------------------------------------------
class test_backpressure extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_backpressure"; endfunction

  virtual task body();
    int unsigned ready_lvls[] = '{100, 80, 50, 30, 10};
    int unsigned idle_lvls[]  = '{0, 20, 60};
    foreach (ready_lvls[i])
      foreach (idle_lvls[j])
        for (int p = 0; p < 2; p++) begin
          cnn_frame_cfg cfg = new_cfg();
          env.sink.ready_pct = ready_lvls[i];
          env.src.idle_pct   = idle_lvls[j];
          cfg.pool_en = p;
          cfg.width   = $urandom_range(8, 40);
          cfg.height  = $urandom_range(6, 16);
          cfg.finalize();
          env.run_frame(cfg);
        end
    env.sink.ready_pct = 100;
    env.src.idle_pct   = 0;
  endtask
endclass : test_backpressure

// -----------------------------------------------------------------------------
class test_back2back extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_back2back"; endfunction

  virtual task body();
    repeat (get_int_arg("NUM_FRAMES", 10)) begin
      cnn_frame_cfg cfg = new_cfg();
      cfg.width  = $urandom_range(3, 24);
      cfg.height = $urandom_range(3, 12);
      cfg.finalize();
      cfg.irq_en = 0;                    // end of frame detected by polling
      env.run_frame(cfg);
    end
  endtask
endclass : test_back2back

// -----------------------------------------------------------------------------
class test_random extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_random"; endfunction

  virtual task body();
    int unsigned n = get_int_arg("NUM_FRAMES", 50);
    repeat (n) begin
      cnn_frame_cfg cfg = rand_cfg();
      // random stress knobs per frame
      int unsigned r = $urandom_range(0, 99);
      if      (r < 50) env.sink.ready_pct = 100;
      else if (r < 80) env.sink.ready_pct = $urandom_range(70, 99);
      else             env.sink.ready_pct = $urandom_range(10, 69);
      env.src.idle_pct = ($urandom_range(0, 1)) ? 0 : $urandom_range(5, 50);
      cfg.irq_en       = $urandom_range(0, 3) != 0;
      env.run_frame(cfg);
    end
  endtask
endclass : test_random
