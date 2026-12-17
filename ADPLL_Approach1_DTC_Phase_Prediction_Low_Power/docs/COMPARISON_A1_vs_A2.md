# Approach 1 vs Approach 2 - side by side (same testbench conventions)

Both packages use the same measurement code (DCO edge timestamps, phase-slope frequency,
moving-average settle band, 16384-point Hann FFT integrated 10 kHz-10 MHz, activity x energy
power) and print the same console layout. Numbers: Approach 1 from `EXPECTED_RESULTS.txt`
of this package (Icarus Verilog), Approach 2 from its own `EXPECTED_RESULTS.txt`.

| Metric | Approach 1 (low power, Yan [8]) | Approach 2 (wideband, Kang [4]) | Better |
|---|---|---|---|
| Tuning range | 1.50-2.05 GHz (0.55 GHz span), 12/12 locked | 1.90-6.10 GHz (4.2 GHz span), 11/11 locked | **A2** (7.6x wider span) |
| Settling time (max over 200 random targets) | 9.92 us (mean 5.0 us) | 2.57 us (mean 1.78 us) | **A2** |
| Lock-flag time | mean 16.2 us, max 27.6 us (paper ~20 us) | mean 2.54 us, max 3.54 us | **A2** |
| Power (model estimate) | 4.00 mW at 1.8 GHz (3.77-4.19 mW over band) | 8.81 / 10.28 / 12.81 mW at 1.9 / 3.5 / 6.1 GHz | **A1** (about 2.5x lower) |
| Integrated phase noise | -42.74 dBc at 1.827 GHz | -34.39 dBc at 3.5 GHz | see note |
| RMS jitter (10 kHz-10 MHz) | 0.90 ps | 1.23 ps | **A1** |
| L(1 MHz) | -118.4 dBc/Hz at 1.827 GHz | -110.6 dBc/Hz at 3.5 GHz | **A1** (also after 20log(3.5/1.827) = 5.6 dB scaling) |
| FoM = 10log[(jitter/1s)^2 (P/1mW)] | about -234.9 dB | about -228.1 dB | **A1** |
| In-band fractional spur | -49.3 dBc at 23.4 kHz (dither on) | not a target of [4] | - |
| PVT corners (model perturbations) | 17/17 locked | 17/17 locked | equal |
| Race stress / fault injection | 40/40 pass, 3/3 faults rejected | same tests exist (fault injection 3/3 rejected per its report) | equal |
| Technology / area (paper) | 55 nm, 0.88 mm2 | 28 nm, 0.055 mm2 | A2 (node scaling) |

**Note on IPN:** IPN in dBc depends on the carrier frequency (+6 dB per octave for the same
timing jitter), so -42.74 dBc at 1.827 GHz and -34.39 dBc at 3.5 GHz cannot be compared
directly. Jitter in ps and FoM are frequency-independent and both favour Approach 1.

**Slide 9 (2.4-2.48 GHz system target):** Approach 2 covers it; Approach 1 does not (its band
ends at 2.05 GHz). Both meet the -100 dBc/Hz at 1 MHz, low-ps jitter and tens-of-us lock
requirements inside their own bands.

**Summary for the slide:** Approach 1 wins on power (about 4 mW vs 10 mW), jitter and FoM -
the purpose of the phase prediction + DTC + 32-stage TDC. Approach 2 wins on tuning range and
lock speed (wideband triple loop). Same outside, different inside.
