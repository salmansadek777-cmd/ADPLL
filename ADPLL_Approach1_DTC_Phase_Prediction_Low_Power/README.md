# Approach 1: Low-Power ADPLL with DTC-Assisted Phase Prediction

1.5 – 2.05 GHz · 24 MHz reference · Vivado project `adpll_yan`

[← Back to the repository overview](../README.md)

## Overview

A normal ADPLL needs a long time-to-digital converter (TDC) to measure a whole oscillator period, and a long TDC burns power. This design avoids that. A **phase predictor** works out where the next divider edge should land, and a **digital-to-time converter (DTC)** shifts the reference edge to that point. The TDC then only has to measure the small leftover, so a short 32-stage TDC is enough instead of 256 stages.

The loop locks in gears. First the coarse oscillator code is predicted straight from the frequency word and checked by counting. Then the loop acquires frequency with the divider count, aligns the divider phase, switches the TDC and DTC on, and narrows its bandwidth three times (about 0.8 MHz, 400 kHz, 100 kHz) for low noise. A sigma-delta dither stops DTC errors from repeating as a spur.

**Why it matters:** lowest power (4.00 mW estimate) and lowest jitter (0.83 ps) of the three approaches. **Trade-off:** the slowest lock flag (16.31 µs mean) and the narrowest range. Based on Yan et al., IEEE Access 2018.

## Marked RTL schematic

The elaborated schematic of `adpll_core` from Vivado. Blue = common ADPLL blocks, orange = the low-power additions, purple = lock control, dark grey = input handling, light grey = behavioural models outside the core.

![Marked RTL schematic](figures/schematic_marked.png)

| # | Block | Instance | What it does |
|---|---|---|---|
| 1 | Reset and start synchronisers | `rst_sync_reg`, `start_sync_reg` | Two flip-flops each, so every block sees reset and start on the same clean 24 MHz edge. |
| 2 | FCW register | `u_fcw` | Holds the frequency word, f_out / 24 MHz (Q7.16, 23 bits), with a 16-bit fraction for the prediction. |
| 3 | Feedback divider | `u_div` | Divides the DCO by N or N+1 down to about 24 MHz and counts DCO cycles per reference period. |
| 4 | Phase prediction logic | `u_pred` | Predicts where the next divider edge lands, so the TDC only measures a small residual. |
| 5 | Sigma-delta dither generator | `u_sdm` | MASH 1-1-1 with an LFSR; shuffles the fractional bits so DTC nonlinearity does not become a spur. |
| 6 | Coarse OTW predictor | `u_otw` | Sets the 5-bit coarse bank straight from FCW (24 MHz per step), then checks it by counting DCO cycles over 16 reference periods. |
| 7 | Frequency-acquisition detector | `u_facq` | Frequency is in when the divider phase stays within 1 DCO cycle for 24 cycles. |
| 8 | Digital loop filter | `u_dlf` | Type-II PI filter with four gears (0.8 MHz down to 100 kHz) and an IIR filter in the last gear; drives the 14-bit fine bank. |
| 9 | PLL lock detector | `u_ld` | Lock when the mean TDC residual stays within ±1 step (5 ps) for three 32-cycle windows. |
| 10 | Lock controller | `u_ctrl` | Runs the steps OTW predict, check, frequency acquire, align, gear 1, gear 2, track, locked. |
| 11 | Not drawn here | `models/` | DCO, DTC, short TDC and the 24 MHz reference are behavioural models outside the core. |

## Marked lock waveform

Simulation set `sim_wave` (testbench `tb_lock_waveform`), Vivado xsim, locking to 1.827 GHz. The window shows 0 to 32.7 µs. Orange dotted lines a to i mark the events; blue lines and time boxes are the Vivado markers placed by `scripts/wave_lock.tcl`.

![Marked lock waveform](figures/waveform_marked.png)

| Mark | Time | Step | What the design is doing |
|---|---|---|---|
| a | 0.375 µs | A RESET RELEASED | The synchronisers release the core. |
| b | 0.583 µs | B OTW PREDICT | FCW is frozen; the coarse bank is set from FCW and checked over 16 reference periods. |
| c | 1.583 / 1.625 µs | C OTW CHECK → D FREQ ACQUIRE | The count matched, no correction. Gear 0 pulls the fine bank with the divider count. |
| d | 3.042 µs | E PHASE ALIGN | Frequency is in; the divider restarts so its edge lands next to the reference edge. |
| e | 3.375 µs | F GEAR1 MEDIUM BW | TDC, DTC and phase prediction switch on; loop at about 0.8 MHz. |
| f | ≈ 4.3 µs | phase settled | Phase error drops into the noise. |
| g | 7.375 µs | G GEAR2 FINE BW | After 16 calm cycles the bandwidth drops to about 400 kHz. |
| h | 11.708 µs | H TRACK 100kHz | Final narrow loop with the IIR filter; lock detector armed. |
| i | 15.708 µs | I LOCKED | Three 32-cycle windows within ±1 TDC step. Lock flag 15.125 µs after start. |

## Tcl console results, metric by metric

All screenshots come from one `run all` of simulation set `sim_1` (`tb_all_metrics`) in Vivado xsim. Every number is measured by the testbench from the simulated DCO edges, not taken from the design's own status flags.

![Start of the console output](figures/console/start_of_output.png)

### Metric 1: frequency tuning range

**Result: PASS.** The design locks at 12 frequencies from 1.50 to 2.05 GHz. Every one locks and the worst error is under 0.1 ppm, far inside the 2 ppm limit. The open-loop DCO reaches 1.440 to 2.235 GHz, so both edges have margin.

![Metric 1: frequency tuning range](figures/console/metric1_tuning_range.png)

### Metric 2: locking and settling time

**Result: PASS.** 200 random frequencies, all locked. The phase settles in 4.99 µs on average (max 8.62 µs). The lock flag is slower, 16.31 µs on average (max 22.88 µs), because it waits for three calm 32-cycle windows before it says yes.

![Metric 2: locking and settling time](figures/console/metric2_lock_time.png)

### Metric 3: power consumption (estimate)

**Result: ESTIMATE.** 4.00 mW at 1.8 GHz (3.77 mW at 1.5 GHz, 4.19 mW at 2.05 GHz), from counted events times energy per event. The short TDC saves about 1.7 mW compared with a full-range one. Real power needs a layout, so it is marked ESTIMATE and not counted as pass or fail.

![Metric 3: power consumption (estimate)](figures/console/metric3_power.png)

### Metric 4: phase noise and jitter

**Result: PASS.** Integrated phase noise −43.41 dBc (10 kHz–10 MHz), 0.83 ps RMS jitter at 1.827 GHz. Spot noise −100.8 dBc/Hz at 100 kHz and −118.0 dBc/Hz at 1 MHz. The dither keeps the fractional spur at −50.97 dBc.

![Metric 4: phase noise and jitter](figures/console/metric4_phase_noise.png)

### Metric 5: PVT robustness (100 samples)

**Result: FAIL.** 99 of 100 samples stay in spec; all 100 lock at start (settling mean 6.12 µs). Sample 57 dropped its lock flag once while the temperature was ramping: the narrow tracking loop could not follow the ramp. The wide fine bank was never the limit. This is reported honestly as FAIL because the rule is 100/100.

![Metric 5: PVT robustness (100 samples)](figures/console/metric5_pvt100_part1.png)
![Metric 5: PVT robustness (100 samples)](figures/console/metric5_pvt100_part2.png)

### Check A: race and asynchronous start

**Result: PASS.** 40 runs with reset and start arriving at the clock edge or at random times. All 40 locked correctly, so the synchronisers work.

![Check A: race and asynchronous start](figures/console/checkA_race.png)

### Check B: fault injection

**Result: PASS.** Three deliberately broken designs were all rejected by the testbench, which shows the checks can fail.

![Check B: fault injection](figures/console/checkB_fault_injection.png)

### Summary

**Result: 1 of 4 metrics failed.** Every verifiable metric passes except PVT robustness at 99/100; both verification checks pass. Approach 1 has the lowest power and lowest jitter of the three, but the slowest lock flag and the narrowest range.

![Summary](figures/console/summary.png)

## Files

| Path | Contents |
|---|---|
| `rtl/` | `adpll_core.v` and its 10 blocks: `fcw_reg`, `feedback_divider`, `phase_prediction_logic`, `sigma_delta_dither`, `coarse_otw_predictor`, `freq_acq_detector`, `digital_loop_filter`, `pll_lock_detector`, `lock_controller`, `seq_divider` |
| `models/` | `adpll_top.v` system top, `dco_model.v`, `dtc_model.v`, `tdc_model.v`, `ref_clock_model.v` |
| `tb/` | `adpll_bench.v` (shared harness), `tb_all_metrics.v` (run all), `tb_m1`…`tb_m5`, `tb_race_stress.v`, `tb_fault_injection.v`, `tb_lock_waveform.v`, `pvt100_samples.v` (the 100 PVT test cases) |
| `scripts/` | `create_project.tcl`, `add_pvt100_to_simsets.tcl`, `run_metric.tcl`, `wave_lock.tcl`, `run_xsim.sh/.bat`, `yosys_check.ys`, `plot_results.py` |
| `docs/` | `ARCHITECTURE.md`, `POWER_MODEL.md`, `LIMITATIONS_AND_DEVIATIONS.md`, `EXPECTED_RESULTS.txt`, `REFERENCES.md`, `PVT100_RUNALL_UPDATE.md`, `reports/` (full analysis, console explained, marked schematic and waveform as .docx), `legacy/` (earlier reports), `figures/` |
| `HOW_TO_RUN.md` | Step-by-step Vivado instructions |

## Run it in Vivado

```tcl
cd C:/path/to/ADPLL_Approach1_DTC_Phase_Prediction_Low_Power    ;# a path without spaces
source scripts/create_project.tcl
launch_simulation
run all
```

`sim_1` prints metrics 1–5, checks A–B and the summary. Set `sim_wave` active for the marked lock waveform. Full instructions: [HOW_TO_RUN.md](HOW_TO_RUN.md).

> Power is an activity-based model estimate; the DCO, TDC, DTC and reference are behavioural models. Results are RTL simulation results.
