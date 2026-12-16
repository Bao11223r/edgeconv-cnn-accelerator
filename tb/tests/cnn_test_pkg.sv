//-----------------------------------------------------------------------------
// File        : cnn_test_pkg.sv
// Description : Test library + simple factory (select with +TEST=<name>).
//-----------------------------------------------------------------------------
package cnn_test_pkg;

  import cnn_tb_pkg::*;

  `include "cnn_base_test.svh"
  `include "test_reg.svh"
  `include "test_func.svh"
  `include "test_stress.svh"
  `include "test_err.svh"
  `include "test_robust.svh"

  // ---------------------------------------------------------------------------
  // Factory
  // ---------------------------------------------------------------------------
  function automatic cnn_base_test create_test(string name, cnn_env env);
    case (name)
      "test_reg_reset"    : begin test_reg_reset    t = new(env); return t; end
      "test_reg_rw"       : begin test_reg_rw       t = new(env); return t; end
      "test_smoke"        : begin test_smoke        t = new(env); return t; end
      "test_kernels"      : begin test_kernels      t = new(env); return t; end
      "test_pool"         : begin test_pool         t = new(env); return t; end
      "test_corner_size"  : begin test_corner_size  t = new(env); return t; end
      "test_saturation"   : begin test_saturation   t = new(env); return t; end
      "test_backpressure" : begin test_backpressure t = new(env); return t; end
      "test_back2back"    : begin test_back2back    t = new(env); return t; end
      "test_random"       : begin test_random       t = new(env); return t; end
      "test_err_cfg"      : begin test_err_cfg      t = new(env); return t; end
      "test_err_tlast"    : begin test_err_tlast    t = new(env); return t; end
      "test_busy_lock"    : begin test_busy_lock    t = new(env); return t; end
      "test_irq"          : begin test_irq          t = new(env); return t; end
      "test_abort"        : begin test_abort        t = new(env); return t; end
      "test_reset_mid_frame": begin test_reset_mid_frame t = new(env); return t; end
      "test_throughput"   : begin test_throughput   t = new(env); return t; end
      default: begin
        $display("[FACTORY] unknown test '%s'", name);
        return null;
      end
    endcase
  endfunction

endpackage : cnn_test_pkg
