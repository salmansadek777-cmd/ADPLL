# Power: what is (and is not) verified

RTL simulation cannot measure the power of a ring DCO, a TDC or a DTC: these are analog
circuits and their power depends on transistor sizing, layout and supply.

`metric3_power` therefore reports an ACTIVITY-BASED ESTIMATE:

    P = E_DCO * (DCO cycles/s) + E_CNT * (counter clocks/s) + E_HS * (CKDCO/4 clocks/s)
      + (E_DIG + E_DTC) * f_ref + E_TDC * (TDC conversions/s) + P_static

The event rates are COUNTED in the simulation after lock (they change with frequency,
e.g. the counter clock halves above 3 GHz because of the /2 path). The energies are
assumed values for a 28 nm-class process, set in `tb/adpll_bench.v`:

| term | value | note |
|---|---|---|
| E_DCO | 0.8305 pJ / DCO cycle | ring oscillator, current proportional to f |
| E_CNT | 0.08 pJ / counter clock | /2 + 7-bit counter + Gray |
| E_HS | 0.40 pJ / CKDCO/4 clock | sync, dither, 31-bit thermometer |
| E_DIG | 12 pJ / ref cycle | reference-domain digital core |
| E_TDC | 8 pJ / conversion | 2-D Vernier |
| E_DTC | 4 pJ / ref cycle | RC DTC + buffer |
| P_static | 3.2 mW | DLL, LDO, bias |

The result is printed at 1.9, 3.5 and 6.1 GHz with a per-block breakdown. Present it as
"estimated with an activity model under the stated energy assumptions", never as
"power verified". Its status in the summary is ESTIMATE, not PASS.
