# Power: what is (and is not) verified

RTL simulation cannot measure the power of a DCO, a TDC or a DTC: these are analog circuits
and their power depends on transistor sizing, layout and supply.  The paper's 4 mW at 1.8 GHz
is a chip measurement (55 nm, 1.2 V; 0.6 V DCO).

`metric3_power` therefore reports an ACTIVITY-BASED ESTIMATE (same method as Approach 2):

    P = E_DCO * (DCO cycles/s) + E_DIV * (divider clocks/s) + E_PRED * (CKDIV cycles/s)
      + E_DIG * f_ref + E_DTC * (DTC conversions/s) + E_TDC * (TDC conversions/s) + P_static

The event rates are COUNTED in the simulation after lock.  The TDC and DTC are only counted
while they are enabled (they are switched off during OTW prediction and frequency
acquisition - one of the low-power measures).  The energies come from the paper's own
1.8 GHz breakdown (DCO 0.84 mW, DTC-assisted TDC 0.8 mW, digital loop 2.36 mW):

| term | value | how it was derived |
|---|---|---|
| E_DCO | 0.4667 pJ / DCO cycle | 0.84 mW / 1.8 GHz |
| E_DIV | 0.30 pJ / DCO cycle | divider part of the 2.36 mW digital share |
| E_PRED | 15 pJ / CKDIV cycle | prediction multiply + ΣΔ dither |
| E_DIG | 60.83 pJ / ref cycle | rest of the digital share (DLF, IIR, OTW, LMS, control) |
| E_DTC | 18.33 pJ / conversion | DTC share of the 0.8 mW |
| E_TDC | 15 pJ / conversion | 32-stage TDC share of the 0.8 mW |
| P_static | 0 | the paper's breakdown has no separate static term |

Because the energies are derived from the 1.8 GHz breakdown, the 1.8 GHz value matches the
paper by construction; it is a consistency check of the model, not a verification.  The
1.5 and 2.05 GHz values are predictions (DCO and divider power scale with frequency).

**Low-power check printed by metric 3:** a conventional full-range TDC must cover a whole DCO
period (256 stages); with the phase prediction + DTC only 32 stages are needed.  The test
prints the extra power of a full-range TDC (8x the TDC energy) against the cost of the DTC and
the prediction logic, i.e. the net saving that is the reason for Approach 1.

Present this as "consistent with the paper under stated assumptions", never as "power
verified".  The status in the summary is ESTIMATE, not PASS - exactly as in Approach 2.
