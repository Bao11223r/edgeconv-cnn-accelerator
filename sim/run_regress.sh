#!/bin/bash
# Regression for Questa Intel FSE (no SV verification license): NO_SVV + NO_COVERAGE
#   compile first:  vlib work; vlog -sv -timescale 1ns/1ps +define+NO_SVV+NO_COVERAGE -f filelist.f
#   usage:          ./run_regress.sh [SEED] [NUM_FRAMES]
SEED=${1:-1}; NF=${2:-100}
mkdir -p logs; : > logs/regress_$SEED.txt
for t in test_reg_reset test_reg_rw test_smoke test_kernels test_pool test_corner_size test_saturation test_backpressure test_back2back test_err_cfg test_err_tlast test_busy_lock test_irq test_abort test_reset_mid_frame test_throughput test_random; do
  L=logs/${t}_$SEED.log
  vsim -c tb_top -sv_seed $SEED +TEST=$t +NUM_FRAMES=$NF -do 'run -all; quit -f' -l $L > /dev/null 2>&1
  p=$(grep -c 'TEST PASSED' $L); m=$(grep 'mismatched' $L | awk '{print $NF}'); f=$(grep 'frames run' $L | awk '{print $NF}')
  e=$(grep -cF -e 'ERROR [' -e '** Error' $L)
  echo "$([ "$p" = 1 ] && echo PASS || echo FAIL)  $t  frames=$f  mismatch=$m  err_lines=$e" | tee -a logs/regress_$SEED.txt
done
