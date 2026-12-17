# PVT-100 comparison of the three approaches (Icarus Verilog 12)

Approach 3 numbers are for revision 2 (1.8 - 3.4 GHz). Revision 1 (2.0 - 3.0 GHz) gave 100/100
with the ML layer on and 87/100 off in Icarus, 100/100 and 85/100 in Vivado.

Same 100 samples (tb/pvt100_samples.v, seed 2026) for all three designs: process spread of DCO
frequency (sigma 2.5 %) and gain (5 %), TDC/DTC LSB (4-5 %), supply +-10 % and temperature
-20 ... 85 C at start, then a temperature (sigma 8 C, max +-25 C) and supply (sigma 0.5 %)
drift after lock. DCO temperature coefficient -100 ppm/C and supply sensitivity 0.2 %/% are
the same assumption for every design. Each design locks inside its own band.
Pass = locked at start AND lock flag never fell during drift/hold AND |frequency error| <= 2 ppm.

| design | drift ramp | passed | failures and their cause |
|---|---|---|---|
| Approach 1 (low-power, 1.5-2.05 GHz) | 1 kHz/us (slow) | **99/100** | sample 57: lock flag fell once from ramp-induced phase error (fine bank only 20 % used); passes at 0.5 kHz/us |
| Approach 2 (wideband, 1.9-6.1 GHz) | 30 us | **80/100** | 19 samples: SSPLL bank (about +-8 MHz) ran to its limit during the drift; 1 sample (4.997 GHz) did not lock at start |
| Approach 3 (ML-assisted, rev 2: 1.8-3.4 GHz) | 30 us | **100/100** | none; 60 hitless background recalibrations, 0 lock losses |
| Approach 3 with background ML layer OFF | 30 us | 83/100 | 17 samples: tracking bank ran to its limit, lock lost once (then relocked) |

How to read it honestly:
* Approach 3 is the only design that passed all 100 samples, and it did so with the hardest
  (fastest) drift ramp. Its ML-off run shows that the background ML layer is what turns 87 into
  100: the 17 extra passes are exactly the samples whose drift exceeds the tracking range.
* Approach 2 fails on range: after lock only its smallest bank moves. 11 of its 20 failing samples
  are also among the 17 that fail for Approach 3 with the ML layer off (large drift samples).
* Approach 1 is nearly as robust on range (wide 51 MHz fine bank at only ~1.8 GHz), but its
  narrow tracking loop needed a drift ramp 30x or more slower than the other two to keep the
  lock flag; at 3 kHz/us it loses lock on ramp error alone. Its one failure is of that kind.
* The ramp for Approach 1 was chosen slow on purpose, so that every design is judged on range
  and calibration, not on ramp speed (real temperature changes take seconds).
* Results depend on the PVT assumptions above; they are simulation results with behavioural
  analog models.

Files: pvt100_all_designs.csv (per sample, all designs), pvt100_pass_count.png (bar chart).
