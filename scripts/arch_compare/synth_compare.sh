#!/bin/bash
# Synthesize the taped-out serial-MAC core and an all-parallel variant to
# the same sky130_fd_sc_hd typical-corner library and compare cell area.
# usage: synth_compare.sh <path to sky130A PDK root>
source ~/eda/oss-cad-suite/environment
HERE="$(cd "$(dirname "$0")" && pwd)"
LIB=$1/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
cd "$HERE"
for top in fir_core fir_core_parallel; do
  src=$([ $top = fir_core ] && echo ../../rtl/fir_core.v || echo fir_core_parallel.v)
  yosys -q -p "read_verilog $src; synth -flatten -top $top; dfflibmap -liberty $LIB; abc -liberty $LIB; opt_clean; tee -o $top.stat.txt stat -liberty $LIB" > /dev/null
  area=$(grep -E 'Chip area' $top.stat.txt | awk '{print $NF}')
  cells=$(grep -E '^ +[0-9]+ +[0-9.]+ +cells$|Number of cells' $top.stat.txt | head -1 | awk '{print $1 == "Number" ? $NF : $1}')
  echo "$top cells=$cells area_um2=$area"
done
