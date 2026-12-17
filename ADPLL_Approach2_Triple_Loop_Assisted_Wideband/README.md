# Approach 2: Triple-Loop Assisted Wideband Fast-Locking ADPLL

1.9 – 6.1 GHz · 153.6 MHz reference · Vivado project `adpll_kang`

[← Back to the repository overview](../README.md)

## Overview

Covering 1.9 to 6.1 GHz with one loop is hard: a loop wide enough to search the whole band is too noisy, and a quiet loop is too slow to search. This design uses **three loops, one after another**, each doing one job well.

1. **Loop 1, automatic frequency calibration (AFC).** A binary search over a 6-bit coarse bank (66.5 MHz per step) finds the right band in a few trials of 16 reference cycles.
2. **Loop 2, counter-assisted PLL (CAPLL).** Counts DCO cycles every reference period and trims 4 bits of 7.44 MHz each until the frequency is in.
3. **Loop 3, sub-sampling PLL (SSPLL).** A triple-stage phase shifter lines up the sampling point, then the low-noise sub-sampling loop closes, with a DTC and on-line DTC gain calibration, driving a 31-cell thermometer bank for fine tracking.

Above 3 GHz a divide-by-2 is switched in front of the counter so the measurement path never runs too fast.

**Why it matters:** by far the widest range of the three, and fast lock (2.56 µs mean flag). **Trade-off:** after lock only the small SSPLL bank (about ±8 MHz) can follow temperature, so PVT robustness is 80/100. Based on Kang et al., Electronics 2024.

## Marked RTL schematic

The elaborated schematic of `adpll_core` from Vivado. Blue = frequency loops (AFC, CAPLL) and their shared parts, green = fine phase loop (SSPLL), orange = CAPLL range limit, purple = control, dark grey = input handling, light grey = behavioural models.

![Marked RTL schematic](figures/schematic_marked.png)

| # | Block | Instance | What it does |
|---|---|---|---|
| 1 | Reset and start synchronisers | `rst_sync_reg`, `start_sync_reg` | Two flip-flops each on the 153.6 MHz reference, so every block starts on the same edge. |
| 2 | FCW register | `u_fcw` | FCW = f / 153.6 MHz (22 bits, 2.34 kHz per LSB), frozen at start. Chooses div2_sel above 3 GHz and the DTC step. |
| 3 | DCO measurement path | `u_meas` | Gray-code DCO cycle counter with a two-flop sync; reports the count difference every reference period. |
| 4 | Loop 1: AFC | `u_afc` | DCO tuning-word preset plus a binary-search frequency estimator on 6 bits; 4-trial window, full search as fallback. |
| 5 | Loop 2: CAPLL | `u_capll` | PI loop on the count error (Kp 0.75, Ki 1/32), 4-bit code; moving-average filter of the last 64 codes for the handover. |
| 6 | Loop 3: SSPLL | `u_sspll` | Delta-sigma + DTC cancel the fraction; DTC gain calibration (LMS), offset generator, triple-stage phase shifter, FCW-scaled PI, lock detector. |
| 7 | Loop sequencer | `u_seq` | Enables AFC, then CAPLL, then SSPLL; adpll_lock = SSPLL locked. Counts lock cycles and reports the active loop. |
| 8 | CAPLL code limit and select | `cap_sum_i`, `capll_dctrl0..3_i` | Adds the phase-shifter trim (−3…+3) to the CAPLL code, clamps it to 0…15, holds 8 until the CAPLL is enabled. |
| 9 | Not drawn here | `models/` | DCO (1.85–6.17 GHz), DTC, sampler, TDC and the 153.6 MHz reference are behavioural models. |

## Marked lock waveform

Simulation set `sim_wave` (testbench `tb_lock_waveform`), Vivado xsim, locking to 3.5 GHz. The window shows 0 to 3.27 µs. Orange dotted lines a to k mark the events; blue lines and time boxes are the Vivado markers placed by `scripts/wave_lock.tcl`.

![Marked lock waveform](figures/waveform_marked.png)

| Mark | Time | Step | What the design is doing |
|---|---|---|---|
| a | 0.059 µs | A RESET RELEASED | The synchronisers release the core. |
| b | 0.091 µs | B AFC SEARCH | Loop 1 starts; each flat level of f_err_khz is one 16-cycle trial of the binary search. |
| c | 0.684 µs | C CAPLL | Coarse band found within one 66.5 MHz step; loop 2 trims the 4 CAPLL bits. |
| d | 1.693 µs | D CAPLL LOCKED | CAPLL phase within 3 DCO cycles for 80 cycles; averaged code applied. |
| e | 1.790 µs | E PS1 FREQUENCY | Phase shifting stage 1: the TDC watches the drift and corrects it, three times. |
| f | 2.298 µs | F PS2 CHECK | Checks that every TDC sample sits in the safe middle half of the period. |
| g | 2.350 µs | G PS2 FLIP 180 | One sample was not safe, so the sampler polarity flips by half a DCO period (skipped when not needed). |
| h | 2.389 µs | H PS3 ZERO POINT | Averages 16 TDC samples to find the zero point. |
| i | 2.493 µs | I LOOP CLOSED | The zero point is loaded and loop 3 closes; DTC gain calibration keeps running. |
| j | 2.806 µs | J LOCKED | 48 cycles within 6 TDC steps. Lock flag 2.715 µs after start. |
| k | 3.266 µs | cursor | Still locked; −507 kHz is a 16-cycle snapshot (0.14 ppm of 3.5 GHz). |

## Tcl console results, metric by metric

All screenshots come from one `run all` of simulation set `sim_1` (`tb_all_metrics`) in Vivado xsim. Every number is measured by the testbench from the simulated DCO edges, not taken from the design's own status flags.

![Start of the console output](figures/console/start_of_output.png)

### Metric 1: frequency tuning range

**Result: PASS.** 11 frequencies from 1.90 to 6.10 GHz, all locked. The open-loop DCO reaches 1.850 to 6.168 GHz, so both band edges have margin.

![Metric 1: frequency tuning range](figures/console/metric1_tuning_range.png)

### Metric 2: locking and settling time

**Result: PASS.** 200 random frequencies, all locked. Settling 1.80 µs on average (max 3.05 µs); lock flag 2.56 µs (max 3.54 µs). The three-loop handover is quick at every frequency.

![Metric 2: locking and settling time](figures/console/metric2_lock_time.png)

### Metric 3: power consumption (estimate)

**Result: ESTIMATE.** 10.28 mW at 3.5 GHz, rising from 8.81 mW at 1.9 GHz to 12.81 mW at 6.1 GHz because the DCO and the counter run faster. Marked ESTIMATE.

![Metric 3: power consumption (estimate)](figures/console/metric3_power.png)

### Metric 4: phase noise and jitter

**Result: PASS.** −34.42 dBc integrated, 1.222 ps RMS jitter at 3.5 GHz. Spot noise −113.5 dBc/Hz at 100 kHz and −109.3 dBc/Hz at 1 MHz. Band edges: −34.11 dBc at 1.9 GHz and −32.33 dBc at 6.1 GHz.

![Metric 4: phase noise and jitter](figures/console/metric4_phase_noise.png)

### Metric 5: PVT robustness (100 samples)

**Result: FAIL.** 80 of 100 samples stay in spec; 100/100 lock at start (settling mean 1.93 µs). After lock only the small SSPLL bank (about ±8 MHz) can move, so in 19 samples the temperature drift pushed it to its limit. One sample (4.997 GHz) did not lock at start.

![Metric 5: PVT robustness (100 samples)](figures/console/metric5_pvt100_part1.png)
![Metric 5: PVT robustness (100 samples)](figures/console/metric5_pvt100_part2.png)

### Check A: race and asynchronous start

**Result: PASS.** 40 random reset and start timings, all locked correctly.

![Check A: race and asynchronous start](figures/console/checkA_race.png)

### Check B: fault injection

**Result: PASS.** Three broken designs, all rejected by the testbench.

![Check B: fault injection](figures/console/checkB_fault_injection.png)

### Summary

**Result: 1 of 4 metrics failed.** Every metric passes except PVT robustness at 80/100. Approach 2 has by far the widest range, but after lock only its smallest bank can follow temperature, which is its weak point.

![Summary](figures/console/summary.png)

## Files

| Path | Contents |
|---|---|
| `rtl/` | `adpll_core.v`, `adpll_sequencer.v`, AFC (`afc_loop`, `binary_search_freq_estimator`, `dco_tuning_word_preset`), CAPLL (`capll_loop`, `capll_dlf`, `capll_lock_detector`, `capll_phase_error_acc`, `moving_average_filter`), SSPLL (`sspll_loop`, `sspll_dlf`, `sspll_lock_detector`, `triple_stage_phase_shifter`, `offset_generator`, `dtc_gain_calibration`, `delta_sigma_mod`, `sync_dither`), `dco_phase_meas`, `fcw_reg`, `seq_divider` |
| `models/` | `adpll_top.v` system top, `dco_model.v`, `dtc_model.v`, `tdc_model.v`, `sampler_model.v`, `ref_clock_model.v` |
| `tb/` | `adpll_bench.v`, `tb_all_metrics.v` (run all), `tb_m1`…`tb_m5`, `tb_race_stress.v`, `tb_fault_injection.v`, `tb_lock_waveform.v`, `pvt100_samples.v` (the 100 PVT test cases) |
| `scripts/` | `create_project.tcl`, `add_pvt100_to_simsets.tcl`, `run_metric.tcl`, `wave_lock.tcl`, `run_xsim.sh/.bat`, `yosys_check.ys`, `plot_results.py` |
| `docs/` | `ARCHITECTURE.md`, `POWER_MODEL.md`, `LIMITATIONS_AND_DEVIATIONS.md`, `EXPECTED_RESULTS.txt`, `REFERENCES.md`, `PVT100_RUNALL_UPDATE.md`, `reports/` (.docx analyses), `figures/` |
| `HOW_TO_RUN.md` | Step-by-step Vivado instructions |

## Run it in Vivado

```tcl
cd C:/path/to/ADPLL_Approach2_Triple_Loop_Assisted_Wideband    ;# a path without spaces
source scripts/create_project.tcl
launch_simulation
run all
```

`sim_1` prints metrics 1–5, checks A–B and the summary. Set `sim_wave` active for the marked lock waveform. Full instructions: [HOW_TO_RUN.md](HOW_TO_RUN.md).

> Power is an activity-based model estimate; the DCO, TDC, DTC and reference are behavioural models. Results are RTL simulation results.
