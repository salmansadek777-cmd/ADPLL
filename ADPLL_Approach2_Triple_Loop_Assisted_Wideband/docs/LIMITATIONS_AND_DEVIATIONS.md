# Limitations and design decisions

## What the simulation proves and what it does not
* The **digital core is real, synthesisable RTL** (Vivado synthesis, out-of-context). The
  **DCO, DTC, sampler, TDC and reference are behavioural models** with timing noise.
  Results are system-level simulation evidence, not silicon.
* **FPGA:** the digital core can be synthesised for an FPGA, but the complete PLL cannot
  run on one: there is no 1.9-6.1 GHz DCO and no ps-resolution TDC/DTC on an FPGA, and the
  CKDCO-domain counter and CKDCO/4 logic need GHz clocks.
* **Phase-noise inputs are assumptions:** DCO -86.4 dBc/Hz at 1 MHz, reference -153 dBc/Hz.
  The test shows how the loop behaves with those sources; it does not prove the oscillator.
* **Power** is a model estimate (see POWER_MODEL.md).
* IPN is worst at the top of the band (6.1 GHz about 1-2 dB worse than 3.5 GHz).
  Run-to-run spread from random noise is about +-0.5 dB.

## Our own design decisions
* **Triple-stage phase shifting:** frequency feed-forward with CAPLL range extension,
  180-degree sampler polarity, fine TDC zero reference.
* **TDC output 8 bit** so that a full 526 ps DCO period at 1.9 GHz fits.
* **Loop gains** (CAPLL Kp=0.75, Ki=1/32; SSPLL KP_COEF=6400, KI_COEF=200 with FCW scaling)
  were tuned by simulation.
* **Offset generator:** derives half a DCO period from the counter value; the final TDC
  reference comes from the phase-shifting stage.
* **DCO F0 = 1.85 GHz:** the code range spans 1.85-6.17 GHz, so 1.9 and 6.1 GHz have a small
  margin (about 1 % at the top). A DCO that is more than about 1 % slow cannot reach 6.1 GHz;
  the PVT corners are therefore run at mid-band frequencies.
* **Reset/start synchronisers** in `adpll_core.v` remove the start/reset race seen in xsim
  (check A tests this).

## How the testbench avoids "fake passes"
* The lock flag alone never passes a test: frequency error, settling time and phase noise are
  computed from the DCO edge times recorded by the testbench.
* A lock flag that rises more than 0.1 us before the phase has settled (104 ns moving
  average within 0.05 DCO cycle) is counted as a failure.
* Fault injection (check B): three deliberately broken designs are all rejected.
* The lock must be held until the end of each measurement window.
* Random frequencies use a fixed seed (reproducible) and can be changed with +SEED.
* Control experiment in metric 4: removing the DCO noise changes the IPN.
* Low-band jitter: at about 1.9 GHz the steady-state phase jitter including > 10 MHz
  components is about 0.02 DCO cycle rms; the 10 kHz-10 MHz IPN is still about -34 dBc there,
  so the extra jitter sits above 10 MHz (DCO noise outside the loop bandwidth).
