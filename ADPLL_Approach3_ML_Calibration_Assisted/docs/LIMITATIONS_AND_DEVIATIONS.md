# Limitations and deviations (read before presenting the numbers)

1. **No single source paper.** The slide deck describes Approach 3 only as a concept
   (block diagram, slide 13, refs [6], [7]). Every block was designed here from the general
   techniques in docs/REFERENCES.md. The numbers are therefore results of this design and its
   models, not a reproduction of a published chip.
2. **Behavioural analog models.** DCO, TDC, reference oscillator and PVT sensors are
   simulation models (models/). Their noise levels are INPUT assumptions: ring DCO
   L(1 MHz) = -100 dBc/Hz at 2.4 GHz, TDC 4 ps LSB with 0.8 LSB INL and 1.5 ps rms noise,
   reference -154 dBc/Hz. Phase noise and jitter follow from these assumptions.
3. **Offline training uses the same model.** `ml/train_models.py` trains the DCO predictor and
   the RL Q-table on the same DCO/loop equations that the simulation uses. On silicon the
   training data would come from a characterisation sweep and the model would fit less well;
   the online learning (NLMS, recalibration samples) is there to absorb that difference, but
   the size of the real mismatch is not known.
4. **PVT sample set.** `tb/pvt100_samples.v` (seed 2026) assumes: DCO frequency process
   sigma 2.5 %, DCO gain sigma 5 %, TDC/DTC LSB sigma 4-5 %, supply +-10 %, temperature
   -20 ... 85 C at start, then a drift of sigma 8 C (max +-25 C) and sigma 0.5 % supply.
   The DCO temperature coefficient is -100 ppm/C and the supply sensitivity 0.2 %/%.
   Pass/fail counts depend on these assumptions.
5. **Drift speed.** In metric 5 the drift is a 30 us ramp: far faster than a real temperature
   change (seconds). It is a hard test for this design; the slower the real drift, the easier.
6. **ML-off ablation.** `ml_bg_en = 0` keeps the start-up calibration (preset + Newton steps,
   TDC model until lock) and switches off everything that runs after lock. It shows what the
   background ML layer adds, not what a design without any ML would do.
7. **Power** is an activity x energy estimate (docs/POWER_MODEL.md), never a measurement.
8. **Tuning range 1.8 - 3.4 GHz** (1.6 GHz span) is a design choice around the 2.4 GHz target;
   the open-loop DCO covers 1.500 - 3.923 GHz so +-10 % process/supply/temperature spread still
   fits at both band edges. A wider band is possible but raises the DCO gain and phase noise.
9. **Integrated phase noise** (about -35 dBc, 1.6-1.8 ps rms) is limited by the assumed ring
   DCO noise and the TDC; it meets this design's own limits (2 ps rms, L(1 MHz) <= -100 dBc/Hz)
   but an LC-DCO design would be quieter.
10. **Area.** The ML engines use many parallel multipliers (about 68.9 k generic gates in
    Yosys). A silicon version would time-share one multiplier (the ML layer runs at most once
    per reference cycle).
11. **Simulator.** All results in docs/EXPECTED_RESULTS.txt were produced with Icarus Verilog
    12. The package has NOT been run in Vivado xsim yet; xsim numbers will differ slightly
    because its random noise sequences differ.
