#!/bin/sh
# Command-line xsim flow (no GUI).  Run from the project root in a shell where
# Vivado's settings64.sh has been sourced.
#   sh scripts/run_xsim.sh tb_all_metrics -testplusarg N=200
#   sh scripts/run_xsim.sh tb_m5_pvt -testplusarg FULL=1
TOP=${1:-tb_all_metrics}; shift
mkdir -p xsim_run && cd xsim_run || exit 1
xvlog ../rtl/*.v ../models/*.v ../tb/adpll_bench.v ../tb/pvt100_samples.v ../tb/$TOP.v || exit 1
xelab -debug off $TOP -s ${TOP}_snap || exit 1
xsim ${TOP}_snap -R "$@" | tee ${TOP}.log
