# Run all (sim_1) with the 100 PVT samples as METRIC 5 - Approach 2

## Why sim_1 still showed 17 corners
The PVT-100 add-on only added a separate simulation set, sim_pvt100 (testbench tb_pvt100.v).
sim_1 runs tb_all_metrics.v, which still called the old 17-corner task metric5_pvt in
tb/adpll_bench.v. Nothing told sim_1 to use the 100 samples.

## What these files change (testbench and scripts only, no design file)
| file | change |
|---|---|
| tb/adpll_bench.v | new task metric5_pvt100 (the 100-sample test, same samples, ramp and pass rule as tb_pvt100.v); the bench now holds the samples (pvt100_samples smp). The old 17-corner task is still there. |
| tb/tb_all_metrics.v | METRIC 5 calls metric5_pvt100; the SUMMARY line shows "N/100 samples in spec after drift". New plusargs +NPVT (default 100) and +PVT_RATE. |
| tb/tb_m5_pvt.v | sim_m5 also runs the 100 samples (+PVT17=1 gives the old 17 corners). |
| tb/pvt100_samples.v | same file as in the add-on (unchanged). |
| scripts/add_pvt100_to_simsets.tcl | new: adds pvt100_samples.v to every simulation set of an existing project. |
| scripts/create_project.tcl | for a fresh project: every simulation set gets pvt100_samples.v. |

## Steps (existing project adpll_kang)
1. Close the simulation if one is open.
2. Copy the four files of `tb/` over the ones in the `tb/` folder of your unzipped package
   (the same folder Vivado uses, e.g. C:/adpll_kang/tb). Replace when asked.
3. Copy both files of `scripts/` into your `scripts/` folder.
4. In the Vivado Tcl console, with the project open:
   ```tcl
   source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts add_pvt100_to_simsets.tcl]
   ```
   It prints "added pvt100_samples.v to sim_1" (and the other sets) and makes sim_1 active.
   This step is needed because adpll_bench.v now uses pvt100_samples.v, so every set that
   compiles adpll_bench.v must also compile it.
5. `launch_simulation` then `run all`.

A fresh project made with the new create_project.tcl needs only step 5.

## What to expect
- METRIC 5 prints all 100 samples, the same table as sim_pvt100, then
  "METRIC 5 : PASS/FAIL (n/100 PVT samples locked and in specification after drift)".
- The summary line 5 shows n/100 samples and the settling time at start.
- The PVT-100 add-on gave 80/100 in Icarus (19 samples run the SSPLL bank to its limit, 1 does not lock), so run all will now show METRIC 5 : FAIL (80/100) and OVERALL 1 of 4 metrics FAILED. That is the honest result of the same rule the ML design is held to.
- The run takes longer: the 100 samples add the same time as one sim_pvt100 run.
  For a quick test add `-testplusarg NPVT=10` to the sim_1 more_options
  (Settings > Simulation > Simulation > xsim.simulate.xsim.more_options).
- Checked in Icarus Verilog 12 with a shortened run all (3 samples, checks A and B after it still pass).
  Not run in Vivado.
