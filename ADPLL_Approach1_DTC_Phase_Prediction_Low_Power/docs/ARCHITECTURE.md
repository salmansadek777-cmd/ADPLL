# Architecture: slide block diagram -> RTL modules

Every block in the Approach-1 block diagram (slide 11) is a separate Verilog module.
Blue = foundational ADPLL blocks (kept unchanged in topology), orange = low-power additions.
Approach 1 has the SAME external interface as Approach 2 (`ckref`, `rst_n`, `start`,
`fcw_in`, `ckdco`, lock flags, `lock_cycles`) and is driven by the SAME kind of testbench,
so the two can be compared metric by metric.  Inside, it is built differently.

| Slide block | Colour | Module (file) | Reference |
|---|---|---|---|
| Reference clock (24 MHz crystal) | blue | `models/ref_clock_model.v` (1 ps rms, -150 dBc/Hz) | [8] Sec.III |
| Frequency Command Word (FCW) | blue | `rtl/fcw_reg.v` (Q7.16, 23 bit) | [8] Fig.1 |
| Feedback divider (multi-modulus, CKV -> CKDIV) | blue | `rtl/feedback_divider.v` (+ Gray-coded cycle counter, restart for phase alignment) | [8] Fig.1, [9] |
| **Phase prediction logic** | orange | `rtl/phase_prediction_logic.v` (fractional accumulator PHR_F, predicted lead K*a, K0 = Tref/(FCW*LSB) by `rtl/seq_divider.v`, background DTC-gain LMS) | [9], [8] Fig.8, [22] |
| **ΣΔ dither generator** | orange | `rtl/sigma_delta_dither.v` (MASH 1-1-1, 3-bit output, LFSR LSB dither, +4 code offset) | [8] Sec.II-B, Fig.5 |
| **Digital-to-time converter (DTC)** | orange | `models/dtc_model.v` (8 bit, 5.1 ps LSB, INL bow + per-code random INL, 0.3 ps jitter) | [8] Sec.II-C, Fig.7 |
| **Reduced-range TDC** | orange | `models/tdc_model.v` (5-bit, 5 ps LSB, +-80 ps, 32 stages instead of 256) | [8] Sec.II-C, Fig.9 |
| Digital loop filter (PI, unchanged topology) + gear shifting | blue | `rtl/digital_loop_filter.v` (type-II PI, 4 gears, IIR in tracking: 4 sections, 2 active since rev. 3) | [8] Sec.II-A |
| **Coarse OTW predictor** | orange | `rtl/coarse_otw_predictor.v` (OTW_C = f(FCW) preset + counter check/correction) | [8] Sec.II-A eq.(5) |
| Frequency acquisition (MSLC "coarse" step) | blue | `rtl/freq_acq_detector.v` (divider-phase error, gear 0) | [8] Fig.3 |
| Multi-step lock control | orange | `rtl/lock_controller.v` (OTW -> FACQ -> ALIGN -> GEAR1 -> GEAR2 -> TRACK) | [8] Sec.II-A, Fig.2 |
| Digital lock indication | blue | `rtl/pll_lock_detector.v` (windowed TDC-residual lock with hysteresis) | slide 9 |
| 0.6 V low-power DCO | blue/orange | `models/dco_model.v` (5-bit coarse x 24 MHz, 14-bit fine x 3.125 kHz, white-FM noise) | [8] Sec.II-D (see note) |
| Digital top | - | `rtl/adpll_core.v` (reset/start synchronisers as in Approach 2) | - |
| System top (digital + models) | - | `models/adpll_top.v` | - |

**Note on the DCO:** slides 10/11 call it a "0.6 V ring-oscillator DCO".  The paper [8]
actually uses a 0.6 V **NMOS LC** DCO (Sec.II-D).  The behavioural model only needs the
tuning law and the phase noise (-120.5 dBc/Hz at 1 MHz), so the simulation is the same either
way; correct the slide wording or say "low-supply DCO".

## Numbers taken from the paper [8]
* Reference 24 MHz; output 1.5-2.05 GHz; coarse DCO step 24 MHz/LSB (= FREF, eq.(5)).
* DTC 8 bit, 5.1 ps LSB, 3-bit ΣΔ dither (effective 0.45 ps); TA-TDC with two 5-bit TDCs.
* Loop bandwidth 100 kHz in tracking; diminishing bandwidth omega_c 1.5 MHz, omega_n 1 MHz,
  omega_f 250 kHz; PI filter followed by a 4th-order IIR.
* Phase noise at 1.827 GHz: -94.47 dBc/Hz @100 kHz, -120.51 @1 MHz; IPN -41.23 dBc, 1.07 ps.
* In-band fractional spur -40.12 dBc at 23.4 kHz (dither on), -19.22 dBc (off).
* Lock ~20 us (Fig.15: 19.93 us). Power 4 mW at 1.8 GHz (DCO 0.84, DTC+TDC 0.8, digital 2.36 mW).

## Lock sequence (mark letters used in the waveform document)
| letter | step | what happens | gear / bandwidth |
|---|---|---|---|
| A | RESET RELEASED | synchronisers released, FCW latched | - |
| B | OTW PREDICT | coarse bank preset from FCW (eq.(5) of [8]) | - |
| C | OTW CHECK | 16-cycle counter check of the prediction, coarse code corrected if needed | - |
| D | FREQ ACQUIRE | divider-phase PI loop on the fine bank (TDC/DTC still off) | gear 0, ~0.8 MHz |
| E | PHASE ALIGN | divider restarted so CKDIV lands next to FREF; filter on hold | - |
| F | GEAR1 MEDIUM BW | DTC-assisted TDC loop closed, fast DTC-gain LMS; left after >= 96 cycles AND 16 calm cycles (|tdc_q| <= 3 LSB), at the latest after 255 cycles | gear 1, ~0.8 MHz |
| G | GEAR2 FINE BW | narrower TDC loop; same adaptive exit rule as gear 1 | gear 3, ~400 kHz |
| H | TRACK 100kHz | final loop + IIR (2 active sections), lock detector armed | gear 2, 100 kHz |
| I | LOCKED | `adpll_lock` = TRACK and windowed TDC residual within +-1 LSB | - |

## Adaptive gear switching and integrator anti-windup (lock-time fix, rev. 2)
The first package used fixed 96-cycle gears. In Vivado xsim one random target settled in
24.46 us (> 20 us) although Icarus never showed more than 13.75 us. The traces showed why:
after PHASE ALIGN the frequency left by FACQ can be 100-300 fine codes off, the 5-bit TDC then
sits at its rail (+15 / -16) for many cycles, the gear-1 integrator winds up on that clipped
error, overshoots, and the loop could be handed to the slow 100 kHz TRACK gear with an offset
still left. Two changes in the digital core remove that tail (same topology, no new blocks):
* `rtl/lock_controller.v`: a gear is only left when the loop is calm, i.e. the TDC residual
  stayed within +-3 LSB for 16 consecutive cycles, after a minimum of 96 cycles; a 255-cycle
  limit guarantees the sequence can never hang.
* `rtl/digital_loop_filter.v`: while the TDC is saturated (gears 1-3) the integrator moves at
  1/4 of its normal rate (anti-windup); the proportional path still slews the phase back.
Result (Icarus, 4 x 100 extra random targets with other seeds + the 200-target metric run):
settling max 8.75-11.2 us instead of 13.75 us, no failures; the lock-flag mean stays ~17 us.
Vivado then printed settle max 9.88 us (PASS).

## IIR order and phase-noise margin (rev. 3)
The rev. 2 run in Vivado passed lock but FAILED metric 4 (IPN -40.98 dBc vs -41.23). Single
683 us records scatter with sigma ~0.45 dB and Icarus averaged only -42.1 dBc, so the margin
was too thin. The spectrum showed noise peaking at 0.4-0.6 MHz: even with every noise source
off, the IPN stopped at -45 dBc. The cause was the phase lag of the two 1/4 IIR sections (pole
~1.1 MHz) near the ~300 kHz loop crossover. Sections 3-4 are now transparent (IIR_SH = 0), which
leaves two poles at ~2.6 MHz. Mean IPN over 32 records: -43.07 dBc (was -42.1), L(1M) about
-118.4 dBc/Hz (was -118.8). Lock and all other metrics still pass.

## How the phase prediction removes most of the TDC range
In fractional-N mode the divider edge lands `a*Tdco` away from the reference edge, where `a`
is the fractional accumulator (PHR_F).  `a` is known one cycle in advance, so the prediction
logic sends `pred = K*a` (K = DTC codes per DCO period) to the DTC through the ΣΔ dither.
The DTC delays CKDIV by that amount, and the TDC only sees the residual (noise + DTC
quantisation + K error), a few ps instead of up to one DCO period (667 ps at 1.5 GHz).
That is why a 32-stage TDC replaces a 256-stage one (metric 3 prints the saving).
K is first computed as Tref/(FCW*LSB) with a bit-serial divider and then trimmed in the
background by a sign-sign LMS that correlates the change of the TDC output with the change
of `a` ([8] Fig.8, after [22]).
