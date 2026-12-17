# ML-Assisted Self-Adaptive ADPLL (1.8 - 3.4 GHz)  -  Approach 3

RTL design and verification testbenches for AMD Vivado 2026.1 (xsim).
Reference 100 MHz, ring DCO, phase-domain ADPLL core (blue blocks of slide 13) with an ML layer
around it (orange blocks): learned TDC gain & linearity model, learned DCO gain predictor,
reinforcement-learning loop-filter controller, drift/anomaly detector and background
recalibration engine. Lock sequence: ML preset -> model-based frequency check -> phase
acquisition -> fine track -> locked (+ background recalibration while locked).

> **Revision 2** (wider range 1.8 - 3.4 GHz, faster lock). The results below are from **Icarus
> Verilog 12**; this revision has not been run in Vivado yet. Revision 1 (2.0 - 3.0 GHz) passed
> everything in Vivado with numbers within a few percent of Icarus, so expect the same here.

```
rtl/      synthesisable digital core, one module per block (13 files, 5 of them ML blocks)
models/   behavioural ring DCO, TDC, reference clock, PVT sensors + system top adpll_top.v
tb/       adpll_bench.v (shared test harness: monitors + all metric routines)
          pvt100_samples.v   - the 100 PVT samples (same file for every design compared)
          tb_all_metrics.v   - everything in one run (metrics 1-5, checks A-B, summary)
          tb_m1_tuning_range.v  tb_m2_lock_time.v  tb_m3_power.v  tb_m4_phase_noise.v  tb_m5_pvt.v
          tb_race_stress.v   tb_fault_injection.v   tb_lock_waveform.v
ml/       train_models.py (offline training of the DCO predictor and the RL Q-table),
          make_pvt100_samples.py (generates tb/pvt100_samples.v and docs/pvt100_samples.csv)
scripts/  create_project.tcl  run_metric.tcl  wave_lock.tcl  run_xsim.sh/.bat
          yosys_check.ys  plot_results.py
docs/     ARCHITECTURE.md, POWER_MODEL.md, LIMITATIONS_AND_DEVIATIONS.md, EXPECTED_RESULTS.txt,
          REFERENCES.md, pvt100_samples.csv, figures/ (lock waveform, PVT-100 ML on/off)
pvt100_addons/  the same 100-sample PVT test for Approach 1 and Approach 2 (drop-in testbench +
          Tcl, expected results), PVT100_COMPARISON.md, chart and per-sample CSV of all designs
vivado_proj/  created by create_project.tcl
```

---------------------------------------------------------------------------------------------
## 1. Create the Vivado project (once)

1. Unzip to a path **without spaces**, e.g. `C:/adpll_ml` (Windows) or `~/adpll_ml`.
2. Start Vivado 2026.1 and open the **Tcl Console** (*Window > Tcl Console* if hidden).
3. Type (forward slashes also on Windows):
   ```tcl
   cd C:/adpll_ml
   source scripts/create_project.tcl
   ```
   This creates `vivado_proj/adpll_ml.xpr` with the design sources and 9 simulation sets:

   | simulation set | testbench | what it prints after `run all` |
   |---|---|---|
   | **`sim_1`** (active) | `tb_all_metrics` | **everything: metrics 1-5, checks A-B, summary table** |
   | `sim_m1` | `tb_m1_tuning_range` | metric 1 - tuning range (17 points) |
   | `sim_m2` | `tb_m2_lock_time` | metric 2 - locking / settling time (500 random frequencies) |
   | `sim_m3` | `tb_m3_power` | metric 3 - power (activity-based estimate) |
   | `sim_m4` | `tb_m4_phase_noise` | metric 4 - phase noise and jitter |
   | `sim_m5` | `tb_m5_pvt` | metric 5 - 100 PVT samples + drift, ML layer on and off |
   | `sim_race` | `tb_race_stress` | check A - start at the clock edge / asynchronous start |
   | `sim_fault` | `tb_fault_injection` | check B - 3 broken designs, all must be rejected |
   | `sim_wave` | `tb_lock_waveform` | clean lock waveform + table of events |

Next time just open `vivado_proj/adpll_ml.xpr` (File > Project > Open).

---------------------------------------------------------------------------------------------
## 2. See ALL results with one "run all"   (simulation set `sim_1`)

1. Make sure `sim_1` is active (Sources > Simulation Sources > right-click `sim_1` > *Make Active*,
   or `current_fileset -simset sim_1`).
2. Flow Navigator > **SIMULATION > Run Simulation > Run Behavioral Simulation**
   (or type `launch_simulation`). The simulator opens and waits at 0 ns.
3. In the Tcl Console type:
   ```tcl
   run all
   ```
4. The console prints, in this order:

   | block | what you see |
   |---|---|
   | METRIC 1 : FREQUENCY TUNING RANGE | open-loop DCO range, then 17 closed-loop locks 1.8-3.4 GHz with measured frequency and error (ppm) |
   | METRIC 2 : LOCKING / SETTLING TIME | 200 random frequencies: settling histogram, Newton-step count, mean/max settling and lock-flag time |
   | METRIC 3 : POWER CONSUMPTION | power per block at 1.8 / 2.4 / 3.4 GHz incl. ML layer and sensors (ESTIMATE) |
   | METRIC 4 : PHASE NOISE / JITTER | IPN and rms jitter at 2.4 GHz, L(100k), L(1M), L(3M), L(10M), band edges, DCO-noise control run |
   | METRIC 5 : PVT ROBUSTNESS | 100 PVT samples (process, supply, temperature, then drift after lock), one line each; then the same 100 samples with the background ML layer OFF |
   | CHECK A : RACE / ASYNC START | 40 locks with `start` at the clock edge or at random times |
   | CHECK B : FAULT INJECTION | 3 deliberately broken designs; each must be rejected |
   | SUMMARY - SIMULATED RESULTS | one table with every result and PASS/FAIL, then the OVERALL lines |

5. The same text is saved in `vivado_proj/adpll_ml.sim/sim_1/behav/xsim/simulate.log`.
   `docs/EXPECTED_RESULTS.txt` is the output to expect (Icarus Verilog).

Run time: 5.8 minutes in Icarus Verilog (rev 1 in Vivado: similar). For a quicker check use fewer runs (section 5),
e.g. `N=50 FULL=0`.

### Results (Icarus Verilog, sim_1)

| metric | result |
|---|---|
| 1 tuning range | 1.80 - 3.40 GHz closed loop, 17/17 locked, worst error 0.35 ppm (DCO open loop 1.500 - 3.923 GHz) |
| 2 lock / settling | 200/200 locked; settling mean 0.22 us, max 0.59 us; lock flag mean 0.53 us, max 0.93 us |
| 3 power (ESTIMATE) | 13.83 mW at 2.4 GHz (12.78 at 1.8, 15.58 at 3.4), incl. ML layer 1.63 mW + sensors 0.50 mW |
| 4 phase noise | IPN -34.40 dBc, 1.79 ps rms jitter at 2.4 GHz; L(1 MHz) -103.6 dBc/Hz (band edges -37.07 / -31.57 dBc) |
| 5 PVT robustness | **100/100** samples locked and in spec after drift (60 hitless recalibrations, 0 relocks); with the background ML layer OFF: 83/100 |
| A race | 40/40 PASS |
| B fault injection | 3/3 faulty designs rejected |

---------------------------------------------------------------------------------------------
## 3. One metric at a time

```tcl
source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts run_metric.tcl]
run_sim sim_m5        ;# makes sim_m5 active, compiles, runs to the end
run_every_tb          ;# sim_m1 .. sim_m5, sim_race, sim_fault one after another
```

---------------------------------------------------------------------------------------------
## 4. Lock waveform   (simulation set `sim_wave`)

```tcl
current_fileset -simset sim_wave
launch_simulation
```
`scripts/wave_lock.tcl` runs automatically: it clears the wave window, adds only these rows,
runs the simulation and places a numbered marker at every event.

| row | meaning |
|---|---|
| `rst_n`, `start` | inputs that start the sequence |
| `step`, `step_name` | 1 A RESET RELEASED, 2 B ML PRESET, 3 C FREQ CHECK, 4 D PHASE ACQ, 5 E FINE TRACK, 6 F LOCKED, 7 G RECAL (only with drift) |
| `coarse_tuned` | ML preset + Newton frequency check done (start of D) |
| `freq_locked` | loop has pulled the frequency into the tracking range (start of E) |
| `phase_locked` | lock detector: phase error < 0.03 cycle for 12 cycles |
| `adpll_locked` | final lock flag (start of F) |
| `f_err_khz` (analog) | DCO frequency minus set frequency: one large value before the ML preset, ~0 from C on |
| `phase_err_ps` (analog) | phase error at the phase detector in ps, 0 until the loop closes in D |

Console event table (2.4 GHz, Icarus):
```
  #   time (us)   event
   1      0.090   A RESET RELEASED
   2      0.140   B ML PRESET
   3      0.250   C FREQ CHECK
   4      0.310   coarse_tuned = 1
   5      0.310   D PHASE ACQ
   6      0.360   freq_locked = 1
   7      0.360   E FINE TRACK
   8      0.480   phase_locked = 1
   9      0.490   adpll_locked = 1
  10      0.490   F LOCKED
```
Zoom to 0 - 0.8 us (lock flag 0.36 us after start). If `step_name` shows numbers, right-click > *Radix > ASCII*; if a result row is
not a curve, right-click > *Waveform Style > Analog*. Picture: `docs/figures/lock_waveform_clean.png`.
To also see the background recalibration (step G), add `-testplusarg DRIFT=1` to the sim_wave
options: after lock the temperature rises by 25 C over 40 us, and G RECAL appears twice
(about 22.5 us and 42.3 us), each followed by F LOCKED again, without the lock flag ever falling.

---------------------------------------------------------------------------------------------
## 5. Change the number of runs or other options

*Settings > Simulation > Simulation tab > xsim.simulate.xsim.more_options*, or in Tcl:
```tcl
set_property -name {xsim.simulate.xsim.more_options} -value {-testplusarg N=50 -testplusarg FULL=0} -objects [get_filesets sim_1]
```
| option | used by | meaning (default) |
|---|---|---|
| `N=` | sim_1, sim_m2 | random frequencies for metric 2 (200; sim_m2: 500) |
| `SEED=` | sim_m2 | random seed (2026) |
| `FULL=` | sim_1, sim_m5 | 1 = also PVT-100 with ML layer OFF, band-edge phase noise, DCO-noise control (1) |
| `CHECKS=` | sim_1 | 1 = also run checks A and B (1) |
| `NRACE=`, `NFAULT=` | sim_1 | runs for check A (40) and per fault in check B (20) |
| `DRIFT_US=` | sim_1, sim_m5 | duration of the temperature/supply drift ramp in metric 5 (30) |
| `NPTS=` | sim_m1 | closed-loop points across the band (17) |
| `N=` | sim_race, sim_fault | runs (40 / 20) |
| `FGHZ_X1000=`, `DRIFT=` | sim_wave | lock frequency in MHz (2400); 1 = add the drift (0) |

---------------------------------------------------------------------------------------------
## 6. What the machine learning does (plain words)

A normal ADPLL is calibrated once, at start-up, for the conditions of that moment. After that
its settings are fixed, so when the chip is a "slow" or "fast" one, when the supply sags or the
temperature changes, the loop has to absorb everything with its small fine-tuning range. Here five
small learning blocks sit around the unchanged ADPLL core and keep re-learning how the circuit
behaves:

1. **Learned TDC gain & linearity model** - the TDC LSB changes with process and temperature.
   The block learns, every reference cycle, how many TDC LSBs one DCO period is, and two small
   correction coefficients (gain and bow non-linearity). The phase detector therefore stays
   correctly scaled on every chip, with no factory trimming.
2. **Learned DCO gain predictor** - a small regression model (6 weights) that predicts the
   DCO capacitor code from the wanted frequency, the temperature and the supply. It is trained
   offline (`ml/train_models.py`) and refined on-chip after every lock and every recalibration,
   so it learns the process offset of its own chip. It also learns the DCO gain from its own
   frequency steps. Result: the DCO is set almost exactly in one step (no binary search); the
   phase settles in 0.2 - 0.6 us and the lock flag rises within about 0.9 us.
3. **RL loop-filter controller** - a small Q-learning agent picks one of four loop bandwidths
   (gears) every 8 reference cycles, using the phase error as its reward: wide for fast pull-in,
   the noise-optimal gear once the error is small. Every gear is stable, so learning can never
   make the loop unstable.
4. **Drift / anomaly detector** - watches how far the fine (tracking) bank has had to move since
   the last calibration (the loop's own measurement of drift) and the temperature/supply
   sensors. Before the tracking bank runs out of range it asks for a recalibration. It also
   learns the normal phase-error level and flags anything abnormal.
5. **Background recalibration engine** - moves the DCO's middle bank by n steps and, in the same
   clock cycle, removes the same frequency from the loop integrator, so the output frequency does
   not jump (hitless). It checks the result for 64 cycles, then keeps it (and gives the predictor
   a new training sample) or rolls it back.

**Why this gives the PVT robustness:** process spread is learned per chip (blocks 1 and 2), and
temperature/supply drift after lock is followed by re-centring the tracking bank in the
background (blocks 4 and 5) instead of letting it run into its limit. Metric 5 shows this
directly: with the ML layer on, 100/100 PVT samples stay locked through the drift (60 hitless
recalibrations, 0 lock losses). With only the start-up calibration (background ML layer off),
17 samples run the tracking bank to its limit and lose lock: 83/100.
`docs/figures/pvt100_ml_on_off.png` shows the largest tracking-bank use of every sample.

---------------------------------------------------------------------------------------------
## 7. Other results and files

* CSV files `metric2_lock_times.csv`, `metric4_psd_2p4GHz.csv` and `metric5_pvt100.csv`
  (every PVT sample, ML on and off) are written to `vivado_proj/adpll_ml.sim/<set>/behav/xsim/`.
  Plots: `python scripts/plot_results.py <that folder>` (needs matplotlib).
* RTL schematic: Flow Navigator > *RTL ANALYSIS > Open Elaborated Design > Schematic*.
* Synthesis of the digital core: Flow Navigator > **Run Synthesis** (top `adpll_core`,
  out-of-context), then *Report Utilization*. Yosys check: `yosys -s scripts/yosys_check.ys`
  (about 68.9 k generic gates, 1 550 flip-flops, 0 problems).
* Command line without the GUI: `sh scripts/run_xsim.sh tb_all_metrics` (Linux) or
  `scripts\run_xsim.bat tb_all_metrics` (Windows, after `settings64.bat`).
* Icarus Verilog (produced `docs/EXPECTED_RESULTS.txt`):
  `iverilog -g2012 -s tb_all_metrics -o a.vvp rtl/*.v models/*.v tb/adpll_bench.v tb/pvt100_samples.v tb/tb_all_metrics.v && vvp -n a.vvp`
* Re-training: `python ml/train_models.py` prints the predictor weights and the Q-table
  (`Q_INIT`) that are pasted into `rtl/ml_dco_gain_predictor.v` / `rtl/ml_rl_filter_controller.v`.

---------------------------------------------------------------------------------------------
## 8. How the numbers are produced

* The testbench records the time of every DCO edge. Frequency = least-squares slope of the DCO
  phase on an ideal reference grid. Settling = last time the 100 ns moving average of the phase
  error left a +-0.05 cycle band. Phase noise = 16384-point FFT of that phase, integrated
  10 kHz - 10 MHz; rms jitter is computed from the integrated phase noise.
* The design's lock flag only tells the testbench when to start measuring. A flag that rises
  more than 30 ns (3 reference cycles) before the phase has settled counts as a FAILURE (check B
  proves this works).
* PVT sample: new chip (learned state cleared), lock at a frequency inside the band, then a
  30 us temperature/supply ramp, 500 cycles hold, frequency measured over 1000 cycles. Pass =
  locked at start AND lock flag never fell during drift/hold AND frequency error <= 2 ppm.
* Power is an activity-count x energy model, always reported as ESTIMATE, never PASS.
* Design details: `docs/ARCHITECTURE.md`; modelling limits: `docs/LIMITATIONS_AND_DEVIATIONS.md`;
  papers used: `docs/REFERENCES.md`.
