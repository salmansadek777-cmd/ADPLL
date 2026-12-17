# Architecture: block diagram -> RTL modules

Every block of the design is a separate Verilog module. The digital core (`rtl/`) is
synthesisable; the analog and mixed-signal blocks are behavioural models (`models/`).

| Block | Module (file) |
|---|---|
| Reference clock (153.6 MHz, -153 dBc/Hz floor) | `models/ref_clock_model.v` |
| Frequency command word (FCW, Q6.16, /2 and DTC-resolution select) | `rtl/fcw_reg.v` |
| Loop 1: AFC (coarse frequency search) | `rtl/afc_loop.v` |
| Binary search frequency estimator (SAR, MSB -> LSB) | `rtl/binary_search_freq_estimator.v` |
| DCO tuning word preset (coarse start value) | `rtl/dco_tuning_word_preset.v` |
| Loop 2: CAPLL (medium-fine frequency correction) | `rtl/capll_loop.v` = `capll_phase_error_acc.v` + `capll_dlf.v` + `capll_lock_detector.v` |
| Moving average filter (smooth hand-over CAPLL -> SSPLL) | `rtl/moving_average_filter.v` (64 codes) |
| Loop 3: digital sub-sampling PLL (fine phase lock) | `rtl/sspll_loop.v` = `offset_generator.v`, `delta_sigma_mod.v`, `dtc_gain_calibration.v`, `sspll_dlf.v`, `sync_dither.v`, `sspll_lock_detector.v` |
| Triple-stage phase shifting (before the SSPLL is closed) | `rtl/triple_stage_phase_shifter.v` |
| DCO frequency/phase measurement (/2, counter, Gray CDC, 1-z^-1), shared by AFC and CAPLL | `rtl/dco_phase_meas.v` |
| Loop switching AFC -> CAPLL -> SSPLL + lock timer | `rtl/adpll_sequencer.v` |
| Bit-serial divider for one-shot constants (DTC gain start value, half-period estimate) | `rtl/seq_divider.v` |
| Digital top | `rtl/adpll_core.v` |
| DCO, 15 bit (6 AFC / 4 CAPLL / 5 SSPLL thermometer) | `models/dco_model.v` |
| DTC, sampler, TDC (inside loop 3) | `models/dtc_model.v`, `models/sampler_model.v`, `models/tdc_model.v` |
| System top (digital core + models) | `models/adpll_top.v` |

## Main design values
* DCO: 1.85-6.17 GHz code range, Kdco 66.5 MHz (AFC, 6 b) / 7.44 MHz (CAPLL, 4 b) /
  531 kHz (SSPLL, 5 b thermometer).
* f_ref = 153.6 MHz, reference noise -153 dBc/Hz.
* TDC 3.5 ps LSB (8-bit output).
* DTC 10 bit, 1.1 ps (2-2.7 GHz) / 750 fs (2.7-5.7 GHz) / 360 fs (> 5.7 GHz), INL 4.5 LSB.
* MASH 1-1 delta-sigma modulator, MAF over 64 codes, /2 counter path above 3 GHz,
  SYNC + dither on CKDCO/4, offset added to the TDC output, DTC gain calibration from QE.

## Lock sequence (the step letters used in the waveform)
| step | name | what happens |
|---|---|---|
| A | RESET RELEASED | reset synchroniser released, waiting for `start` |
| B | AFC SEARCH | preset code, then 4-trial windowed binary search (full 6-bit search if the result hits the window edge), 16 ref cycles per trial |
| C | CAPLL | counter-based phase accumulator + PI filter on the 4 CAPLL bits |
| D | CAPLL LOCKED | MAF code applied, residue passed to the SSPLL |
| E | PS1 FREQUENCY | phase shifter stage 1: frequency feed-forward |
| F | PS2 CHECK | stage 2: is the sampling point inside the safe window? |
| G | PS2 FLIP 180 | stage 2: sampler polarity flipped by 180 degrees (only if needed) |
| H | PS3 ZERO POINT | stage 3: TDC zero reference = 16-sample average |
| I | LOOP CLOSED | SSPLL loop closed, DTC gain calibration running in the background |
| J | LOCKED | SSPLL lock -> final `adpll_lock` |
