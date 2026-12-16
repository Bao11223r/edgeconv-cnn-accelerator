#!/bin/bash
# Totals over every class-testbench and UVM log in logs/ (after make regress / uvm_regress)
cd "$(dirname "$0")"
L=logs
cls=$(ls $L/test_*_*.log 2>/dev/null)
uvm=$(ls $L/cnn_uvm_*_*.log 2>/dev/null)
sum() { awk '{s+=$NF} END {print s+0}'; }
echo "class TB : runs=$(echo "$cls" | grep -c .) passed=$(grep -l 'TEST PASSED' $cls | wc -l)" \
     "frames=$(grep -h 'frames run' $cls | sum)" \
     "checked=$(grep -h 'matched beats' $cls | grep -v mis | sum)" \
     "mismatched=$(grep -h 'mismatched beats' $cls | sum)" \
     "sva_fail=$(grep -h 'SVA\]' $cls | wc -l)"
if [ -n "$uvm" ]; then
  echo "UVM      : runs=$(echo "$uvm" | grep -c .) passed=$(grep -l 'TEST PASSED' $uvm | wc -l)" \
       "frames=$(grep -ho 'frames=[0-9]*' $uvm | cut -d= -f2 | awk '{s+=$1} END {print s+0}')" \
       "checked=$(grep -ho 'matched=[0-9]*' $uvm | grep -v mis | cut -d= -f2 | awk '{s+=$1} END {print s+0}')" \
       "mismatched=$(grep -ho 'mismatched=[0-9]*' $uvm | cut -d= -f2 | awk '{s+=$1} END {print s+0}')" \
       "sva_fail=$(grep -h 'SVA\]' $uvm | wc -l)"
fi
grep -h 'PERF' $L/test_throughput_1.log 2>/dev/null | grep -o '[0-9]*x[0-9]* pool=.*' | head -8
