//-----------------------------------------------------------------------------
// File        : cnn_uvm_pkg.sv
// Description : UVM environment for EdgeConv. Reuses the stimulus object
//               (cnn_frame_cfg), the golden model (cnn_ref_model) and the
//               covergroups (cnn_coverage) of the class-based testbench.
//-----------------------------------------------------------------------------
package cnn_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import cnn_tb_pkg::*;

  `include "cnn_uvm_apb.svh"
  `include "cnn_uvm_regs.svh"
  `include "cnn_uvm_axis.svh"
  `include "cnn_uvm_env.svh"
  `include "cnn_uvm_seq.svh"
  `include "cnn_uvm_tests.svh"
endpackage : cnn_uvm_pkg
