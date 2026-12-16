#!/bin/bash
#------------------------------------------------------------------------------
# EdgeConv - open-source synthesis (Yosys + yosys-slang, nextpnr-ecp5)
#   ./run_syn.sh            -> both flows
#   ./run_syn.sh xc7        -> Artix-7 / 7-series utilization (synth_xilinx)
#   ./run_syn.sh ecp5       -> Lattice ECP5 synthesis + place & route + Fmax
# Needs yosys with the slang plugin (oss-cad-suite) and nextpnr-ecp5.
# Results go to syn/out/. Vivado numbers for Artix-7 timing are not produced
# here: synth_xilinx gives resource counts only.
#------------------------------------------------------------------------------
set -e
cd "$(dirname "$0")"
FLOW=${1:-all}
FREQ=${FREQ:-100}                     # target clock for nextpnr (MHz)
mkdir -p out
RTL="../rtl/cnn_acc_pkg.sv ../rtl/sync_fifo.sv ../rtl/apb_regfile.sv ../rtl/cnn_ctrl.sv \
     ../rtl/line_buffer_win.sv ../rtl/conv3x3_mac.sv ../rtl/relu_quant.sv \
     ../rtl/maxpool2x2.sv ../rtl/cnn_acc_top.sv"

if [ "$FLOW" = all ] || [ "$FLOW" = xc7 ]; then
  yosys -m slang -l out/xc7_yosys.log -p "
    read_slang $RTL --top cnn_acc_top;
    synth_xilinx -family xc7 -top cnn_acc_top -flatten;
    tee -o out/xc7_utilization.txt stat;
  " > /dev/null
  echo "== Artix-7 (synth_xilinx) ==";  sed -n '/Number of cells/,$p' out/xc7_utilization.txt | head -40
fi

if [ "$FLOW" = all ] || [ "$FLOW" = ecp5 ]; then
  yosys -m slang -l out/ecp5_yosys.log -p "
    read_slang $RTL --top cnn_acc_top;
    synth_ecp5 -top cnn_acc_top -json out/ecp5.json;
    tee -o out/ecp5_utilization.txt stat;
  " > /dev/null
  nextpnr-ecp5 --25k --package CABGA381 --json out/ecp5.json --freq "$FREQ" \
               --seed 1 --report out/ecp5_pnr_report.json -l out/ecp5_nextpnr.log \
               --placer heap --timing-allow-fail > /dev/null 2>&1
  echo "== ECP5-25F (nextpnr) =="
  grep -E "Max frequency for clock" out/ecp5_nextpnr.log | tail -1
  grep -A12 "Device utilisation" out/ecp5_nextpnr.log | grep -E "TRELLIS_(IO|FF|COMB|RAMW)|MULT18X18D" | head -6
fi
