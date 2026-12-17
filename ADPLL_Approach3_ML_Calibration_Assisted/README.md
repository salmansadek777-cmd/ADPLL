# Approach 3: ML Calibration-Assisted Self-Adaptive ADPLL

1.8 – 3.4 GHz · 100 MHz reference · Vivado project `adpll_ml` · revision 2

[← Back to the repository overview](../README.md)

## Overview

A standard phase-domain ADPLL core (reference, phase/frequency detector, loop filter, ring DCO, feedback accumulator) with a small **machine-learning layer** around it.

- **Learned DCO gain predictor.** A 6-weight linear model, trained offline in `ml/train_models.py`, turns the frequency word, temperature and supply into the DCO code in one step, then makes up to four Newton checks. No band search.
- **RL filter controller.** Tabular Q-learning (8 states × 4 gears) picks the loop bandwidth, from about 2 MHz down to 250 kHz, from the phase error.
- **TDC gain and linearity model.** Learns the DCO period in TDC steps (LMS and Newton–Raphson) and corrects TDC bow, on line.
- **Drift and anomaly detector + background recalibration engine.** After lock, they watch the tracking code; when temperature drifts far, the acquisition bank is moved and the integrator shifted in the same cycle, so lock is never lost (hitless recalibration).

There is no neural network: the models are a few weights and a small Q-table that fit in on-chip registers. The `ml_bg_en` input turns the background layer off for the ablation study (**ML Learning Layer OFF**).

**Why it matters:** the fastest lock (0.22 µs mean settling, 0.51 µs mean flag) and the only design that passes all 100 PVT samples. **Trade-off:** the highest estimated power (13.83 mW, including 1.63 mW for the ML layer) and slightly higher jitter than Approach 1.

## Marked RTL schematic

The elaborated schematic of `adpll_core` from Vivado with every block numbered. Colours follow the block diagram: blue = common ADPLL blocks, orange = ML blocks, purple = control (lock sequencer), dark grey = input handling and DCO code logic, light grey = models outside the core.

![Marked RTL schematic](figures/schematic_marked.png)

| # | Block | Instance | What it does |
|---|---|---|---|
| 1 | Reset and start synchronisers | `rst_sync`, `start_sync` | Line up the outside reset and start with the 100 MHz reference. |
| 2 | FCW register | `u_fcw` | Holds FCW = f_out / 100 MHz (Q6.16, 22 bits, 1.53 kHz per LSB), captured when start rises. |
| 3 | Feedback accumulator | `u_fbacc` | Counts DCO edges with an 8-bit Gray counter and unwraps them into the integer DCO phase. |
| 4 | Phase/frequency detector | `u_pfd` | Reference phase minus DCO phase (count + TDC fraction) = phase error; after a restart it measures frequency. |
| 5 | TDC gain and linearity model (ML) | `u_tdcml` | Learns the DCO period in TDC steps and the bow terms; gives the fractional phase. |
| 6 | Lock sequencer | `u_seq` | Steps A to F: preset, frequency check, phase acquisition, fine track, locked; drives the lock flags. |
| 7 | Phase lock detector | `u_ld` | Lock after 12 cycles with |phase error| < 0.03 cycle; unlock after 8 cycles above 0.15 cycle. |
| 8 | Learned DCO gain predictor (ML) | `u_pred` | 6-weight model gives the DCO code from FCW, temperature and supply in one step; learns on line and sets the loop gain. |
| 9 | RL filter controller (ML) | `u_rl` | Q-learning, 8 states × 4 gears; every 8 cycles picks the loop bandwidth. |
| 10 | Digital loop filter | `u_dlf` | Type-II PI filter driving the 12-bit tracking code; gear, gain, pre-load and hitless offset come from the ML blocks. |
| 11 | Drift / anomaly detector (ML) | `u_det` | Averages the tracking code (drift) and the phase error against a learned baseline; asks for a recal or a relock. |
| 12 | Background recal engine (ML) | `u_rec` | Moves the acquisition bank by n and the integrator by −400n in one cycle (hitless), checks 64 cycles, commits or rolls back. |
| 13 | Code split + output registers | operators | Splits the effective code into PVT bank (18 MHz), acquisition bank (1 MHz) and tracking codes; counts ML operations for the power model. |
| 14 | Not drawn here | `models/` | DCO, TDC, 100 MHz reference and PVT sensors are behavioural models outside the core. |

## Marked lock waveform

Simulation set `sim_wave` (testbench `tb_lock_waveform`), Vivado xsim, locking to 2.4 GHz. The window shows 0 to 3.17 µs. Orange dotted lines a to i mark the events; blue boxes are the Vivado markers from `scripts/wave_lock.tcl`.

![Marked lock waveform](figures/waveform_marked.png)

| Mark | Time | Step | What the design is doing |
|---|---|---|---|
| a | 0.090 µs | A RESET RELEASED | Core released; DCO at reset codes (PVT bank 58, acquisition 64, tracking mid-scale). |
| b | 0.140 µs | B ML PRESET | FCW captured (2.4 GHz); the DCO is about +205 MHz off. The predictor is asked for a code. |
| c | 0.190 µs | preset lands | The 6-weight model writes PVT bank 46, acquisition bank 67 in one step. Error under 0.3 MHz, no search. |
| d | 0.250 µs | C FREQ CHECK | Error measured over 4 cycles; below one step, so the Newton correction is 0. |
| e | 0.310 µs | D PHASE ACQ | Integrator pre-loaded, loop closed; RL picks gear 0 (widest). |
| f | 0.360 µs | E FINE TRACK | Phase error under 0.1 cycle for 4 cycles; frequency is in. |
| g | 0.480 µs | phase_locked | 12 cycles in a row under 0.03 cycle (12.5 ps at 2.4 GHz). |
| h | 0.490 µs | F LOCKED | adpll_locked rises; the background layer switches on. |
| i | 3.002 µs | cursor | Steady lock. Step G (RECAL) appears only when something drifts (`+DRIFT=1`). |

## Tcl console results, metric by metric

All screenshots come from one `run all` of simulation set `sim_1` (`tb_all_metrics`) in Vivado xsim. Every number is measured by the testbench from the simulated DCO edges, not taken from the design's own status flags.

![Start of the console output](figures/console/start_of_output.png)

### Metric 1: frequency tuning range

**Result: PASS.** 17 frequencies from 1.80 to 3.40 GHz, all locked. The open-loop DCO covers 1.500 to 3.923 GHz.

![Metric 1: frequency tuning range](figures/console/metric1_tuning_range.png)

### Metric 2: locking and settling time

**Result: PASS.** 200 random frequencies, all locked. Settling 0.22 µs on average (max 0.45 µs); lock flag 0.51 µs (max 0.76 µs). The one-step ML preset removes the search that the other designs need.

![Metric 2: locking and settling time](figures/console/metric2_lock_time.png)

### Metric 3: power consumption (estimate)

**Result: ESTIMATE.** 13.83 mW at 2.4 GHz (12.78 at 1.8 GHz, 15.58 at 3.4 GHz), including 1.63 mW for the ML layer and 0.50 mW for PVT sensors. The highest of the three, the price of the extra logic. Marked ESTIMATE.

![Metric 3: power consumption (estimate)](figures/console/metric3_power.png)

### Metric 4: phase noise and jitter

**Result: PASS.** −34.50 dBc integrated, 1.766 ps RMS jitter at 2.4 GHz. Spot noise −110.5 dBc/Hz at 100 kHz and −104.2 dBc/Hz at 1 MHz. Band edges −37.12 dBc (1.8 GHz) and −31.82 dBc (3.4 GHz).

![Metric 4: phase noise and jitter](figures/console/metric4_phase_noise.png)

### Metric 5: PVT robustness and calibration

**Result: PASS.** 100 of 100 samples in spec after drift (cold-start settling mean 0.31 µs, max 0.53 µs), with 60 hitless recalibrations and 0 relocks. With the background ML layer OFF only 83/100 pass: the 17 extra passes are exactly the samples whose drift exceeds the tracking range. This is the proof that the ML layer does real work.

![Metric 5: PVT robustness and calibration](figures/console/metric5_pvt100_part1.png)
![Metric 5: PVT robustness and calibration](figures/console/metric5_pvt100_part2.png)
![Metric 5: PVT robustness and calibration](figures/console/metric5_pvt100_part3.png)

### Check A: race and asynchronous start

**Result: PASS.** 40 random reset and start timings, all locked correctly.

![Check A: race and asynchronous start](figures/console/checkA_race.png)

### Check B: fault injection

**Result: PASS.** Three faults injected (a false early lock flag at step B, FCW +16 LSB, TDC gain 0); all three rejected.

![Check B: fault injection](figures/console/checkB_fault_injection.png)

### Summary

**Result: All metrics met.** All four verifiable metrics pass and both checks pass. Approach 3 locks fastest and is the only design robust across all 100 PVT samples; the cost is the highest estimated power and slightly higher jitter than Approach 1.

![Summary](figures/console/summary.png)

## Files

| Path | Contents |
|---|---|
| `rtl/` | `adpll_core.v`, `fcw_reg`, `feedback_accumulator`, `phase_freq_detector`, `digital_loop_filter`, `lock_detector`, `lock_sequencer`, `seq_divider`, and the ML blocks `ml_tdc_model`, `ml_dco_gain_predictor`, `ml_rl_filter_controller`, `ml_drift_anomaly_detector`, `ml_background_recal` |
| `models/` | `adpll_top.v` system top, `dco_model.v` (ring DCO), `tdc_model.v`, `ref_clock_model.v`, `pvt_sensor_model.v` |
| `tb/` | `adpll_bench.v`, `tb_all_metrics.v` (run all), `tb_m1`…`tb_m5`, `tb_race_stress.v`, `tb_fault_injection.v`, `tb_lock_waveform.v`, `pvt100_samples.v` (the 100 PVT test cases) |
| `ml/` | `train_models.py` (offline training of the DCO predictor and the Q-table), `make_pvt100_samples.py` (generates the 100 PVT samples) |
| `scripts/` | `create_project.tcl`, `run_metric.tcl`, `wave_lock.tcl`, `run_xsim.sh/.bat`, `yosys_check.ys`, `plot_results.py` |
| `pvt100_addons/` | The same 100-sample test as drop-in add-ons for Approach 1 and 2, the per-sample CSV and chart |
| `docs/` | `ARCHITECTURE.md`, `POWER_MODEL.md`, `LIMITATIONS_AND_DEVIATIONS.md`, `EXPECTED_RESULTS.txt`, `REFERENCES.md`, `pvt100_samples.csv`, `reports/` (full analysis, defense script), `figures/` |
| `HOW_TO_RUN.md` | Step-by-step Vivado instructions (written before the Vivado run of revision 2; the Vivado results are in this README) |

## Run it in Vivado

```tcl
cd C:/path/to/ADPLL_Approach3_ML_Calibration_Assisted    ;# a path without spaces
source scripts/create_project.tcl
launch_simulation
run all
```

`sim_1` prints metrics 1–5, checks A–B and the summary. Set `sim_wave` active for the marked lock waveform. Full instructions: [HOW_TO_RUN.md](HOW_TO_RUN.md).

> Power is an activity-based model estimate; the DCO, TDC, DTC and reference are behavioural models. Results are RTL simulation results.
