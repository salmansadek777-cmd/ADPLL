# Low-Power DTC-Assisted ADPLL with Phase Prediction (1.5 - 2.05 GHz)

RTL design and verification testbenches for AMD Vivado 2026.1 (xsim).
Reference 24 MHz, DCO 1.5 - 2.05 GHz, lock sequence: coarse tuning -> frequency acquisition ->
phase alignment -> DTC-assisted TDC phase lock (three gears) -> locked.

```
rtl/      synthesisable digital core, one module per block (11 files)
models/   behavioural DCO, DTC, TDC, reference clock + system top adpll_top.v
tb/       adpll_bench.v (shared test harness: monitors + all metric routines)
          tb_all_metrics.v   - everything in one run (metrics 1-5, checks A-B, summary)
          tb_m1_tuning_range.v  tb_m2_lock_time.v  tb_m3_power.v  tb_m4_phase_noise.v  tb_m5_pvt.v
          tb_race_stress.v   tb_fault_injection.v   tb_lock_waveform.v
scripts/  create_project.tcl  run_metric.tcl  wave_lock.tcl  run_xsim.sh/.bat
          yosys_check.ys  plot_results.py
docs/     ARCHITECTURE.md, POWER_MODEL.md, LIMITATIONS_AND_DEVIATIONS.md, EXPECTED_RESULTS.txt,
          REFERENCES.md, the .docx reports, figures/
vivado_proj/  created by create_project.tcl
```

---------------------------------------------------------------------------------------------
## 1. Create the Vivado project (once)

1. Unzip to a path **without spaces**, e.g. `C:/adpll_yan` (Windows) or `~/adpll_yan`.
2. Start Vivado 2026.1 and open the **Tcl Console** (*Window > Tcl Console* if hidden).
3. Type (forward slashes also on Windows):
   ```tcl
   cd C:/adpll_yan
   source scripts/create_project.tcl
   ```
   This creates `vivado_proj/adpll_yan.xpr` with the design sources and 9 simulation sets:

   | simulation set | testbench | what it prints after `run all` |
   |---|---|---|
   | **`sim_1`** (active) | `tb_all_metrics` | **everything: metrics 1-5, checks A-B, summary table** |
   | `sim_m1` | `tb_m1_tuning_range` | metric 1 - tuning range |
   | `sim_m2` | `tb_m2_lock_time` | metric 2 - locking / settling time (500 random frequencies) |
   | `sim_m3` | `tb_m3_power` | metric 3 - power (activity-based estimate) |
   | `sim_m4` | `tb_m4_phase_noise` | metric 4 - phase noise, jitter, spur |
   | `sim_m5` | `tb_m5_pvt` | metric 5 - PVT corners and calibration |
   | `sim_race` | `tb_race_stress` | check A - start at the clock edge / asynchronous start |
   | `sim_fault` | `tb_fault_injection` | check B - 3 broken designs, all must be rejected |
   | `sim_wave` | `tb_lock_waveform` | clean lock waveform + table of events |

Next time just open `vivado_proj/adpll_yan.xpr` (File > Project > Open).

---------------------------------------------------------------------------------------------
## 2. See ALL results with one "run all"   (simulation set `sim_1`)

1. Make sure `sim_1` is active (Sources window > Simulation Sources > right-click `sim_1` >
   *Make Active*, or `current_fileset -simset sim_1`).
2. Flow Navigator > **SIMULATION > Run Simulation > Run Behavioral Simulation**
   (or type `launch_simulation`). The simulator opens and waits at 0 ns.
3. In the Tcl Console type:
   ```tcl
   run all
   ```
4. The console prints, in this order:

   | block | what you see |
   |---|---|
   | METRIC 1 : FREQUENCY TUNING RANGE | open-loop DCO range, then 12 closed-loop locks 1.50-2.05 GHz with measured frequency and error (ppm) |
   | METRIC 2 : LOCKING / SETTLING TIME | 200 random frequencies: settling-time histogram, mean/max settling time, lock-flag time, worst frequency error |
   | METRIC 3 : POWER CONSUMPTION | power per block at 1.5 / 1.8 / 2.05 GHz (activity x energy, marked ESTIMATE) |
   | METRIC 4 : PHASE NOISE / JITTER | integrated phase noise and rms jitter at 1.827 GHz, L(100k), L(1M), band edges, noise-source controls, fractional spur |
   | METRIC 5 : PVT ROBUSTNESS | 17 process/voltage/temperature corners: lock, settling, frequency error, DTC gain estimate |
   | CHECK A : RACE / ASYNC START | 40 locks with `start` driven exactly at the clock edge or at random times |
   | CHECK B : FAULT INJECTION | 3 deliberately broken designs; each must be rejected |
   | SUMMARY - SIMULATED RESULTS | one table with every result and PASS/FAIL, then the OVERALL lines |

   Every metric block ends with `METRIC n : PASS/FAIL` (metric 3: `ESTIMATE`), every check
   with `CHECK A/B : PASS/FAIL`. The last lines are
   `OVERALL: 0 of 4 verifiable metrics FAILED -> ALL VERIFIABLE METRICS MET` and
   `0 of 2 verification checks FAILED -> TESTBENCH CHECKS PASSED`.
5. The same text is saved in
   `vivado_proj/adpll_yan.sim/sim_1/behav/xsim/simulate.log`.
   `docs/EXPECTED_RESULTS.txt` shows the output to expect (made with Icarus Verilog; xsim
   numbers differ slightly because the random noise sequences differ between simulators).

Run time: about 12 minutes in Icarus Verilog; xsim is similar or slower. For a quick
check use fewer runs (section 5), e.g. `-testplusarg N=50 -testplusarg CHECKS=0`.

---------------------------------------------------------------------------------------------
## 3. Run one metric or one check on its own

```tcl
close_sim                                 ;# if a simulation is open
current_fileset -simset sim_m4            ;# any set from the table in section 1
launch_simulation
run all
```
Shortcut procedures (load once per Vivado session):
```tcl
source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts run_metric.tcl]
run_sim sim_m4          ;# one testbench
run_every_tb            ;# sim_m1 .. sim_m5, sim_race, sim_fault one after another
```
Each set writes its own `vivado_proj/adpll_yan.sim/<set>/behav/xsim/simulate.log`.

---------------------------------------------------------------------------------------------
## 4. The lock waveform   (simulation set `sim_wave`)

```tcl
close_sim
current_fileset -simset sim_wave
launch_simulation
```
`scripts/wave_lock.tcl` runs by itself: it adds only the signals below, runs the simulation,
and places a numbered marker at every event. Then use *View > Zoom Fit* and zoom to 0-20 us.
(If the signals do not appear, type
`source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts wave_lock.tcl]`.)

Read it top to bottom like a counter waveform - each event causes the next:

| row | meaning |
|---|---|
| `rst_n`, `start` | inputs: reset released, then the lock sequence is started |
| `step`, `step_name` | current step: 1 A reset released, 2 B coarse prediction, 3 C coarse check, 4 D frequency acquisition, 5 E phase alignment, 6 F TDC loop wide band, 7 G TDC loop narrow band, 8 H tracking, 9 I locked |
| `coarse_tuned` | rises when the coarse bank is set (end of C) |
| `freq_locked` | rises when the frequency is acquired (end of D) |
| `phase_locked` | rises when the phase error stayed small for 3 windows (in H) |
| `adpll_locked` | final lock flag (start of I) |
| `f_err_khz` (analog) | DCO frequency minus set frequency: large in B-D, settles to ~0 |
| `phase_err_ps` (analog) | phase error measured by the TDC (0 until the TDC loop closes in F), settles to ~0 |

The Tcl console also prints the event table (time of every step and flag) and the lock time.
If `step_name` shows numbers, right-click it > *Radix > ASCII*; if a result row is not a curve,
right-click it > *Waveform Style > Analog*.
A picture of the same waveform (from Icarus): `docs/figures/lock_waveform_clean.png`.
Other frequency: `-testplusarg FGHZ_X1000=2000` in the sim_wave settings (section 5).

---------------------------------------------------------------------------------------------
## 5. Change the number of runs or other options

*Settings > Simulation > Simulation tab > xsim.simulate.xsim.more_options*, or in Tcl:
```tcl
set_property -name {xsim.simulate.xsim.more_options} -value {-testplusarg N=50 -testplusarg CHECKS=0} -objects [get_filesets sim_1]
```
| option | used by | meaning (default) |
|---|---|---|
| `N=` | sim_1, sim_m2 | random frequencies for metric 2 (200; sim_m2: 500) |
| `FULL=` | sim_1, sim_m4, sim_m5 | 1 = all PVT corners, band edges, spur test (1) |
| `CHECKS=` | sim_1 | 1 = also run checks A and B (1) |
| `NRACE=`, `NFAULT=` | sim_1 | runs for check A (40) and per fault in check B (20) |
| `N=` | sim_race, sim_fault | runs (40 / 20) |
| `FGHZ_X1000=` | sim_wave | lock frequency in MHz (1827) |

---------------------------------------------------------------------------------------------
## 6. Other results and files

* CSV files `metric2_lock_times.csv` (every lock run) and `metric4_psd_1p827GHz.csv`
  (phase-noise spectrum) are written to `vivado_proj/adpll_yan.sim/<set>/behav/xsim/`.
  Plots: `python scripts/plot_results.py <that folder>`.
* RTL schematic: Flow Navigator > *RTL ANALYSIS > Open Elaborated Design > Schematic*.
* Synthesis of the digital core: Flow Navigator > **Run Synthesis** (top `adpll_core`,
  out-of-context), then *Report Utilization*. Implementation/bitstream are not needed.
* Command line without the GUI: `sh scripts/run_xsim.sh tb_all_metrics` (Linux) or
  `scripts\run_xsim.bat tb_all_metrics` (Windows, after `settings64.bat`).
* Icarus Verilog (produced `docs/EXPECTED_RESULTS.txt`):
  `iverilog -g2012 -s tb_all_metrics -o a.vvp rtl/*.v models/*.v tb/adpll_bench.v tb/tb_all_metrics.v && vvp -n a.vvp`

---------------------------------------------------------------------------------------------
## 7. How the numbers are produced

* The testbench records the time of every DCO edge. Frequency = least-squares slope of the DCO
  phase on an ideal reference grid. Settling = last time the 167 ns moving average of the phase
  error left a +-0.05 cycle band. Phase noise = 16384-point FFT of that phase, integrated
  10 kHz - 10 MHz.
* The design's lock flag only tells the testbench when to start measuring. A flag that rises
  before the phase has really settled counts as a FAILURE (check B proves this works).
* Power is an activity-count x energy model and is always reported as ESTIMATE, never PASS.
* Design details: `docs/ARCHITECTURE.md`; modelling limits: `docs/LIMITATIONS_AND_DEVIATIONS.md`.

## Reference
The architecture follows N. Yan et al., "A Low Power All-Digital PLL With -40dBc In-Band
Fractional Spur Suppression for NB-IoT Applications," IEEE Access, vol. 7, pp. 7897-7904, 2019,
doi:10.1109/ACCESS.2018.2890073. Full list: `docs/REFERENCES.md`.
