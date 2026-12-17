# PVT-100 add-on for Approach 2 (wideband triple-loop ADPLL, project adpll_kang)

Adds the same 100-sample PVT + drift test that the ML-assisted design (Approach 3) runs in its
metric 5, so the three designs are compared on identical samples. No design file is changed.

## Install
1. Copy `tb/tb_pvt100.v` and `tb/pvt100_samples.v` into the `tb/` folder of the unzipped
   adpll_approach2 package, and `scripts/add_pvt100_simset.tcl` into its `scripts/` folder.
2. Open the project in Vivado, then in the Tcl console:
   ```tcl
   source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts add_pvt100_simset.tcl]
   launch_simulation
   run all
   ```
   Run time: about 8 minutes in Icarus Verilog. For a quick look add `-testplusarg N=10` (first 10 samples) or
   `-testplusarg FIRST=50 -testplusarg N=25` to the sim_pvt100 more_options.
3. Per-sample results are also written to `pvt100_results.csv` in the simulation folder.

## What one sample does
1. Applies the sample's chip: DCO frequency factor (process x temperature x supply at start),
   DCO bank gains, TDC LSB and DTC LSB (tb/pvt100_samples.v, identical for all three designs:
   DCO temperature coefficient -100 ppm/C, supply sensitivity 0.2 %/%).
2. Resets and locks at a frequency inside this design's own band (position pos[i]).
3. Ramps temperature and supply to the sample's end values; the DCO follows.
   Drift ramp: a fixed 30 us ramp (RATE=0), the same as the ML design's metric 5.
4. Holds 500 reference cycles and measures the true frequency error over 1000 cycles.
Pass = locked at start AND the lock flag never fell during drift/hold AND |error| <= 2 ppm.

## Why this drift ramp
This design's loop follows a 30 us ramp with almost no phase error (checked at 300 kHz/us: TDC error 0-1 LSB until the bank reaches its limit), so the fast ramp is not what makes it fail; the failures are range exhaustion.

## Result (Icarus Verilog 12; not run in Vivado)
80/100 passed. 99/100 locked at start (settle mean 1.91 us, max 2.83 us); sample 23 (4.997 GHz) did not lock at start. 19 samples failed because the drift pushed the SSPLL bank to its limit (the loop has no way to move the coarser banks after lock), after which the frequency runs away by hundreds of ppm.
Full console output: `EXPECTED_RESULTS_PVT100.txt`; per-sample data: `pvt100_results.csv`.
