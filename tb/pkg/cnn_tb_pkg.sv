//-----------------------------------------------------------------------------
// File        : cnn_tb_pkg.sv
// Description : Verification component package (class library).
//               Include order follows the dependency graph.
//-----------------------------------------------------------------------------
package cnn_tb_pkg;

  `include "cnn_tb_defs.svh"
  `include "tb_log.svh"
  `include "cnn_frame_cfg.svh"
  `include "apb_master.svh"
  `include "apb_monitor.svh"
  `include "axis_agents.svh"
  `include "cnn_coverage.svh"
  `include "cnn_ref_model.svh"
  `include "cnn_scoreboard.svh"
  `include "cnn_env.svh"

endpackage : cnn_tb_pkg
