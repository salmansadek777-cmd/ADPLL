# Limitations and deviations from Yan et al. [8] (state these in the meeting)

## What the simulation proves and what it does not
* The **digital core is real, synthesisable RTL** (checked with Yosys: 0 problems,
  784 flip-flops; to be synthesised in Vivado out-of-context). The **DCO, DTC, TDC and
  reference are behavioural models** with timing noise. Results are system-level simulation
  evidence, not silicon.
* **Simulator:** the expected results in `EXPECTED_RESULTS.txt` were produced with Icarus
  Verilog 12 (Vivado was not available where the package was built). The code uses only
  constructs that xsim also accepts; random-noise sequences differ between simulators, so
  expect small differences (IPN about +-0.5 dB, lock times about +-1 us).
* **FPGA:** the digital core can be synthesised, but the complete PLL cannot run on an FPGA
  (no 1.5-2 GHz DCO, no ps-resolution DTC/TDC).
* **Phase-noise inputs are assumptions calibrated to the paper:** DCO -121 dBc/Hz at 1 MHz
  (paper measures -120.5 with the loop closed), reference 1 ps rms, TDC input noise 2 ps rms,
  DTC INL 0.3 LSB bow + 0.3 LSB rms random per code, DTC jitter 0.3 ps (the paper gives no INL
  number; the noise breakdown shows the DTC INL is the largest in-band contributor). The test shows that the
  loop design reaches the paper's numbers with those sources; it does not prove the circuits.
* **Power** is a model estimate derived from the paper's own breakdown (see POWER_MODEL.md).
* **Area / technology** (55 nm, 0.88 mm2) cannot be checked in RTL - reported as N/A.

## Deviations / own design decisions
* **DTC position:** in [8] the DTC delays the reference (FREF path). Here it delays the
  divider output CKDIV (feedback path), as in the phase-prediction ADPLL of [9]. Both remove
  the same predicted fractional phase; the feedback-path version lets the prediction run in
  the CKDIV domain without an extra clock-domain crossing.
* **DCO type:** slide 11 says ring oscillator; [8] uses an NMOS LC DCO at 0.6 V. Only the
  tuning law and noise are modelled, so this does not change the results.
* **DCO banks:** 5-bit coarse bank with 24 MHz/LSB (as eq.(5) of [8]) + a 14-bit fine bank
  with 3.125 kHz/LSB. The paper uses a medium bank and a ΣΔ-dithered fine bank; one wide fine
  bank gives the same resolution in simulation.
* **Frequency acquisition** uses the divider-phase error (1 DCO cycle resolution); the
  paper's coarse/medium MSLC steps are merged into gear 0 + gear 1.
* **Gear bandwidths:** gear 0 ~0.8 MHz, gear 1 ~0.8 MHz, gear 2 ~400 kHz, tracking 100 kHz
  (paper: 1.5 MHz / 1 MHz / 250 kHz / 100 kHz). The 400 kHz middle gear was chosen because
  the 5-bit TDC saturates easily; it gave the most reliable lock over the band.
* **IIR order (rev. 3):** the paper uses a 4th-order IIR after the PI filter. The RTL keeps the
  four sections, but sections 3-4 are now transparent (IIR_SH = 0), so the active filter is
  2nd order (two poles at ~2.6 MHz). With sections 3-4 at 1/4 (pole ~1.1 MHz, rev. 1-2) their
  phase lag caused noise peaking at 0.4-0.6 MHz; in Vivado that version printed IPN -40.98 dBc
  and FAILED metric 4. Tested alternatives (all four at 1/2, other P/I gains, 2nd-order MASH)
  gave 0.3-1 dB less improvement. The paper gives no coefficients.
* **DTC-gain estimation:** sign-sign LMS on the CHANGE of the TDC output vs the CHANGE of
  the residue `a`, with a dead zone of 1/8 period. The paper's form (sign(0.5-PHR_F) x PHE_F)
  was tried first: when frac(FCW) is small the residue ramps slowly, the loop tracks the gain
  error out and the plain correlation drifts. Step 1/4 code until lock, 1/256 code after.
* **ΣΔ dither:** MASH 1-1-1 on the 8 fractional bits with a 1-bit LFSR LSB dither and a fixed
  +4 code offset (keeps the dithered code above 0). The paper only says "3-bit pseudo-random
  dither".
* **Loop gains** (KP_COEF = 790, KI_COEF = 1319 with FCW scaling, 100 kHz bandwidth) and the
  lock-detector windows were set by simulation; the paper gives the bandwidth only.
* **FCW** is 23 bits (Q7.16).

## Results that do not match the paper - report them, do not hide them
(numbers from the run in EXPECTED_RESULTS.txt)
* **Dither on/off spur difference:** with dither ON the 23.4 kHz spur is -49.3 dBc (paper
  -40.12, so the model is 9 dB cleaner), and with dither OFF it is -47.1 dBc, not the paper's
  -19.22 dBc. The paper's large OFF spur comes from the measured DTC non-linearity of the
  silicon (cell mismatch, supply coupling); the modelled INL (0.3 LSB bow + 0.3 LSB random) is
  small and the TDC noise already randomises the truncation error. So the simulation confirms
  the ON level but does NOT reproduce the 20.9 dB improvement. (With a 2x larger random INL
  the dither did lower the IPN by about 2 dB in our tuning runs, but the spur still did not
  change much.)
* **L(1 MHz)** is -118.4 dBc/Hz against the paper's -120.5 (2.1 dB worse). The 1 MHz level is
  set by the in-band noise rolling off through the loop + IIR and by the DCO. A steeper IIR
  lowers L(1M) to about -120 but adds phase lag and raises the IPN, so the IIR was chosen to
  meet the IPN with margin (IPN is the metric shared with Approach 2).
* **L(100 kHz)** is -100.9 dBc/Hz (paper -94.47, "better than -94 in-band"): 6 dB lower than
  the paper, because the IPN and jitter (the metrics shared with Approach 2) were matched first.
* **IPN** -42.74 dBc / 0.90 ps in the summary run (-43.39 dBc in tb_m4 alone) against
  -41.23 dBc / 1.07 ps. 32 repeated 1.827 GHz records: mean -43.07 dBc, sigma ~0.45 dB, worst
  -41.90 dBc. The floor is the sum of the white timing noises at the TDC input (TDC 5 ps
  quantisation + 2 ps noise, DTC INL, 1 ps reference): with every noise source switched off the
  IPN is about -48.5 dBc. Vivado xsim printed about 0.5 dB more than Icarus in both runs
  compared so far, so expect roughly -42.2 dBc there, still ~1 dB inside the target.
* **Lock flag time:** settling (phase within +-0.05 cycle) is 2-10 us (max 9.92 us over 200
  targets), below the paper's 20 us. The lock FLAG (windowed detector) comes later: mean
  16.2 us (paper 19.93 us); a few targets take up to ~28 us because the 5-bit TDC saturates
  during the first gear. The pass criterion is the same as Approach 2 (settling time, not the
  flag).
* **Vivado vs Icarus (rev. 2 fix):** the first package FAILED metric 2 in Vivado xsim (settle
  max 24.46 us) while Icarus showed 13.75 us. The noise sequences and event ordering of the two
  simulators differ, so the rare slow case could not be reproduced exactly; its mechanism
  (integrator wind-up on a saturated TDC, fixed-length gears) was fixed instead, see
  ARCHITECTURE.md. Vivado then printed settle max 9.88 us (PASS). With the rev. 3 IIR the worst
  case over 600 Icarus targets is 9.9 us, leaving ~10 us margin.
* **Slide 9 band (2.40-2.48 GHz)** is outside this approach's 1.5-2.05 GHz range (the paper's
  range). Approach 1 meets the slide-9 noise, jitter and lock-time requirements only inside
  its own band.

## How the testbench avoids "fake passes" (same rules as Approach 2)
* A lock flag alone never passes a test: frequency error, settling time and phase noise are
  computed from DCO edge times recorded by the testbench.
* A lock flag that rises more than 0.1 us before the phase has settled (167 ns moving
  average within 0.05 DCO cycle) counts as a failure.
* Fault injection (`tb_fault_injection`): lock flag tied to OTW lock, to FACQ lock, and DTC
  gain forced to 0 - all three are rejected.
* Race stress (`tb_race_stress`): start driven on the clock edge with a blocking assignment
  and at random asynchronous offsets.
* Control experiments in metric 4: TDC noise off and DCO noise off, one at a time.
