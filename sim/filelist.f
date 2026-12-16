// ---------------- include dirs ----------------
+incdir+../tb/pkg
+incdir+../tb/tests
// ---------------- RTL ----------------
../rtl/cnn_acc_pkg.sv
../rtl/sync_fifo.sv
../rtl/apb_regfile.sv
../rtl/cnn_ctrl.sv
../rtl/line_buffer_win.sv
../rtl/conv3x3_mac.sv
../rtl/relu_quant.sv
../rtl/maxpool2x2.sv
../rtl/cnn_acc_top.sv
// ---------------- TB ----------------
../tb/if/apb_if.sv
../tb/if/axis_if.sv
../tb/if/rst_if.sv
../tb/pkg/cnn_tb_pkg.sv
../tb/tests/cnn_test_pkg.sv
../tb/sva/cnn_acc_sva.sv
../tb/tb_top.sv
