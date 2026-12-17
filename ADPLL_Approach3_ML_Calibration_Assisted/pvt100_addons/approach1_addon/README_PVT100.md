# PVT-100 add-on for Approach 1 (low-power ADPLL, project adpll_yan)

Adds the same 100-sample PVT + drift test that the ML-assisted design (Approach 3) runs in its
metric 5, so the three designs are compared on identical samples. No design file is changed.

## Install
1. Copy `tb/tb_pvt100.v` and `tb/pvt100_samples.v` into the `tb/` folder of the unzipped
   adpll_approach1 package, and `scripts/add_pvt100_simset.tcl` into its `scripts/` folder.
2. Open the project in Vivado, then in the Tcl console:
   ```tcl
   source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts add_pvt100_simset.tcl]
   launch_simulation
   run all
   ```
   Run time: about 50-80 minutes in Icarus Verilog (the slow drift ramp needs up to 6 ms of simulated time per sample). For a quick look add `-testplusarg N=10` (first 10 samples) or
   `-testplusarg FIRST=50 -testplusarg N=25` to the sim_pvt100 more_options.
3. Per-sample results are also written to `pvt100_results.csv` in the simulation folder.

## What one sample does
1. Applies the sample's chip: DCO frequency factor (process x temperature x supply at start),
   DCO bank gains, TDC LSB and DTC LSB (tb/pvt100_samples.v, identical for all three designs:
   DCO temperature coefficient -100 ppm/C, supply sensitivity 0.2 %/%).
2. Resets and locks at a frequency inside this design's own band (position pos[i]).
3. Ramps temperature and supply to the sample's end values; the DCO follows.
   Drift ramp: 1.0 kHz/us (RATE=1.0).
4. Holds 500 reference cycles and measures the true frequency error over 1000 cycles.
Pass = locked at start AND the lock flag never fell during drift/hold AND |error| <= 2 ppm.

## Why this drift ramp
This design's tracking loop is narrow (about 50 kHz natural frequency) and its lock detector allows only about 3.5 TDC LSB (17 ps) mean phase error. A fast ramp (30 us) makes it lose lock from ramp error alone (checked: at 3 kHz/us the phase error is 5 LSB). A real temperature change takes seconds, so the ramp here is 1 kHz/us, slow enough that the result shows range and calibration, not ramp speed.

## Result (Icarus Verilog 12; not run in Vivado)
99/100 passed. 100/100 locked at start (settle mean 6.03 us, max 13.46 us). Sample 57 lost the lock flag once during the drift although its fine bank was only 20 % used: the cause is the ramp-induced phase error of the narrow tracking loop, not the tuning range. With +RATE=0.5 the same sample passes. No sample ran the fine bank to its limit (largest use 69 %).
Full console output: `EXPECTED_RESULTS_PVT100.txt`; per-sample data: `pvt100_results.csv`.
