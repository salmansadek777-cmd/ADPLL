# Architecture - ML-assisted self-adaptive ADPLL (1.8 - 3.4 GHz)

The design follows the block diagram of Approach 3 (slide 13): a conventional phase-domain
ADPLL core (blue blocks) with a machine-learning layer around it (orange blocks). The ML layer
never replaces the TDC, the loop filter or the DCO; it watches them, predicts their settings and
re-calibrates them in the background.

```
                 +--------------------------- ML LAYER (orange) ---------------------------+
                 |  learned TDC gain &   learned DCO gain   RL filter    drift / anomaly   |
                 |  linearity model      predictor          controller   detector          |
                 |        |                  |   ^              |            |    ^         |
                 |        |                  |   |  training    |            v    |         |
                 |        |                  |   +---- background recalibration engine     |
                 +--------|------------------|------------------|----------------|---------+
                          v eps              v preset/acq       v gear           v hitless offset
 Ref XO 100 MHz --> PFD (TDC + R_R accumulator) --> digital loop filter --> DCO (PVT/acq/trk banks) --> RF out
                          ^                                                         |
                          +------------- feedback accumulator (DCO edge counter) <--+
                                                     PVT sensors (T, VDD) --> predictor, detector
```

## Blue blocks (conventional core)

| block | file | function |
|---|---|---|
| FCW register | `rtl/fcw_reg.v` | FCW = f_out/f_ref, Q6.16 (18.0 - 34.0 for 1.8 - 3.4 GHz), captured at `start` |
| Feedback divider / accumulator | `rtl/feedback_accumulator.v` | Gray-coded 8-bit DCO edge counter sampled on CKREF, unwrapped to integer phase NV |
| Phase/frequency detector (TDC) | `rtl/phase_freq_detector.v` + `models/tdc_model.v` | R_R += FCW; PHE = R_R - (NV + eps); `restart` re-aligns R_R (used for frequency measurement) |
| Digital loop filter | `rtl/digital_loop_filter.v` | type-II PI, 4 gears (a,r) = (3,7),(4,9),(5,11),(6,13), ~2 MHz ... 250 kHz bandwidth |
| DCO | `models/dco_model.v` | ring DCO, PVT bank 7 b x 18 MHz, acquisition bank 7 b x 1 MHz, tracking bank 12 b x 2.5 kHz; F0 1.50 GHz -> 1.500 - 3.923 GHz open loop |
| Lock detector | `rtl/lock_detector.v` | lock: abs(PHE) < 0.03 cycle for 12 cycles; unlock: > 0.15 cycle for 8 cycles |
| Lock sequencer | `rtl/lock_sequencer.v` | steps A - F (+ G background), see below |

## Orange blocks (ML layer)

| block | file | what it learns / does |
|---|---|---|
| Learned TDC gain & linearity model | `rtl/ml_tdc_model.v` | learns the DCO period in TDC LSBs (P = 2 abs(code_r - code_f), LMS + Newton-Raphson reciprocal, no divider) so eps = code/P is correct for any process/temperature; in lock two decorrelation-LMS coefficients remove residual gain error and the bow-shaped INL |
| Learned DCO gain predictor | `rtl/ml_dco_gain_predictor.v` | regression model c = w0 + w1 xf + w2 xT + w3 xV + w4 xf xT + w5 xf xV (trained offline by least squares, `ml/train_models.py`), refined online by NLMS after every lock/recalibration; learns the DCO gain 1/k from its own frequency steps (bit-serial divider) and sets the loop-filter normalisation G_T. Replaces the binary/SAR search: preset + up to 4 Newton steps |
| RL filter controller | `rtl/ml_rl_filter_controller.v` | tabular Q-learning, 8 states (error bucket x trend), 4 actions (gears), reward = -mean abs(PHE), gamma 1/2, learning rate 1/32, hysteresis; Q-table pre-trained offline, keeps learning on-chip while not locked |
| Drift / anomaly detector | `rtl/ml_drift_anomaly_detector.v` | EWMA of the tracking-bank offset (> 1024 codes for 8 cycles -> drift request); learned baseline of the locked phase error -> anomaly (relock) |
| Background recalibration engine | `rtl/ml_background_recal.v` | hitless re-centring: acq += n and integrator -= 400 n in the same cycle, 64-cycle validation, commit (new training sample) or rollback |
| PVT sensors | `models/pvt_sensor_model.v` | temperature (1 C LSB) and supply (0.25 % LSB), one conversion per us |

`ml_bg_en` (register in `models/adpll_top.v`, default 1) switches the background ML layer off
for the ablation run in metric 5: no online predictor learning, RL off (fixed gear 1), no drift
detection or recalibration, TDC model frozen after lock. Only the start-up calibration remains.

## Lock sequence (signal `step_name` in the waveform)

| step | name | what happens | typical duration (2.4 GHz) |
|---|---|---|---|
| A | RESET RELEASED | waits for `start` | - |
| B | ML PRESET | predictor computes the DCO code from FCW, temperature and supply and writes it directly (PVT + acquisition banks) | ~0.11 us |
| C | FREQ CHECK | PFD restart, frequency measured over 4 cycles; Newton step on the acquisition bank if needed (max 4; after 2 steps a residual of 1 MHz is left to the loop, so measurement noise cannot cause extra steps) | 0.06 - 0.3 us |
| D | PHASE ACQ | loop closed with pre-loaded integrator; RL controller picks the gear; ends after 4 cycles with abs(PHE) < 0.1 cycle | ~0.05 us |
| E | FINE TRACK | frequency inside the tracking range, waiting for the lock detector (12 cycles) | ~0.12 us |
| F | LOCKED | `adpll_lock` = 1; drift detector, TDC model and recal engine run in the background | - |
| G | RECAL | (background, inside F) hitless re-centring after a temperature/supply drift | ~0.8 us each |

A lost lock or an anomaly in F restarts from B with the warm (already learned) model.

## Synthesis

`yosys -s scripts/yosys_check.ys` synthesises `adpll_core` (all blue + orange digital blocks)
without errors: about 68.9 k generic gates and 1 550 flip-flops (most of the area is the
multipliers of the ML engines; a real design would time-share one multiplier).
