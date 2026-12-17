# Power model (metric 3) - ACTIVITY-BASED ESTIMATE

RTL simulation cannot measure the power of a ring DCO, a TDC or a sensor. The testbench
therefore counts switching events during 2 000 locked reference cycles and multiplies them by
an energy per event. The result is always printed as ESTIMATE, never PASS/FAIL.

| part | counted event | energy / power | note |
|---|---|---|---|
| ring DCO | DCO cycles | 1.60 pJ / cycle | ~3.8 mW at 2.4 GHz, 130 nm-class ring oscillator |
| feedback accumulator | DCO cycles | 0.15 pJ / cycle | 8-bit counter + Gray code at f_DCO |
| TDC | conversions (1 per ref cycle) | 20 pJ / conversion | 8-bit, full-period, rising and falling edge |
| reference-domain core | reference cycles | 25 pJ / cycle | PFD, loop filter, lock detector, sequencer at 100 MHz |
| ML layer | multiply-accumulate operations counted in the RTL (`ml_op_cnt`) | 1.5 pJ / operation | TDC model, predictor, RL agent, detector, recal engine |
| PVT sensors | - | 0.50 mW | temperature sensor + supply monitor, 1 conversion/us |
| static | - | 3.00 mW | LDO, bias, reference buffer |

Why the power is higher than a plain ADPLL: the 100 MHz reference makes the core and the TDC
run 4x more often than with a 24 MHz reference, the ring DCO burns more than an LC tank, and
the ML layer (about 1.6 mW) plus the sensors (0.5 mW) are always on. This is the price of the
fast lock and the continuous self-calibration.

The energies are assumptions chosen to be typical of published 65-130 nm designs; they are
inputs of the model, not results. Change them in `tb/adpll_bench.v` (E_*_PJ, P_*_MW).
