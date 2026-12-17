# ADPLL: All-Digital Phase-Locked Loop

Final-year design project (FYDP), BRAC University EEE, Group 02.

This repository holds three ADPLL designs, written in Verilog and verified in **AMD Vivado 2026.1 (xsim)**, plus the presentation website used in the FYDP D defense. Every design has its RTL, behavioural models, testbenches, Tcl scripts, the 100-sample PVT test, marked schematic and waveform, and the Tcl console results with an explanation.

| | Approach 1 | Approach 2 | Approach 3 |
|---|---|---|---|
| Folder | [Low power, DTC phase prediction](ADPLL_Approach1_DTC_Phase_Prediction_Low_Power/) | [Triple-loop assisted, wideband](ADPLL_Approach2_Triple_Loop_Assisted_Wideband/) | [ML calibration assisted](ADPLL_Approach3_ML_Calibration_Assisted/) |
| Main idea | Phase prediction + DTC so a short 32-stage TDC is enough | Three loops in sequence: AFC search, counter-assisted PLL, sub-sampling PLL | Learned presets, Q-learning bandwidth control, background recalibration |
| Reference clock | 24 MHz | 153.6 MHz | 100 MHz |
| Tuning range (closed loop) | 1.50 – 2.05 GHz | 1.90 – 6.10 GHz | 1.80 – 3.40 GHz |
| Mean settling time | 4.99 µs | 1.80 µs | **0.22 µs** |
| Mean lock-flag time | 16.31 µs | 2.56 µs | **0.51 µs** |
| Power (activity estimate) | **4.00 mW** @ 1.8 GHz | 10.28 mW @ 3.5 GHz | 13.83 mW @ 2.4 GHz |
| Integrated phase noise / RMS jitter | −43.41 dBc / **0.83 ps** | −34.42 dBc / 1.222 ps | −34.50 dBc / 1.766 ps |
| Spot noise at 1 MHz | −118.0 dBc/Hz | −109.3 dBc/Hz | −104.2 dBc/Hz |
| PVT-100 robustness | 99/100 | 80/100 | **100/100** (83/100 with ML off) |
| Race check / fault injection | PASS / 3 of 3 | PASS / 3 of 3 | PASS / 3 of 3 |

All numbers are from the Vivado `sim_1` "run all" summaries shown in each approach folder. Power is an activity-based model estimate, because power cannot be measured in RTL simulation. The oscillator, TDC, DTC and reference are behavioural models.

---

## What an ADPLL is

A phase-locked loop (PLL) makes a high-frequency clock that is locked to a slow, very stable reference crystal. Every radio needs one: to receive Wi-Fi at 2.437 GHz, the phone must generate exactly 2.437 GHz inside itself and keep it there while the temperature and battery voltage change.

A classic PLL is analog: a charge pump, an RC loop filter and a voltage-controlled oscillator. An **all-digital PLL** replaces each of those with digital logic, so it shrinks with every new CMOS process and can be tuned by software. Since Staszewski's single-chip Bluetooth radio at Texas Instruments (IEEE JSSC, 2004), ADPLLs have become a standard part of phone radios and processor clocking.

```
             FCW (frequency control word = f_out / f_ref)
                 |
 f_ref  --> [ Phase detector / TDC ] --> [ Digital loop filter ] --> [ DCO ] --> f_out
              ^                                                         |
              |_______________ [ Feedback counter / divider ] <---------|
```

| Block | What it does |
|---|---|
| Reference clock | A crystal ticking at a slow, precise rate. It is the ruler. |
| Time-to-digital converter (TDC) | Measures how early or late the oscillator edge is compared with the reference, in steps of a few picoseconds. That number is the phase error. |
| Digital loop filter | Arithmetic: a proportional part reacts quickly, an integral part remembers. It starts with a wide bandwidth for speed and narrows for low noise. |
| Digitally controlled oscillator (DCO) | Its frequency is set by a digital code that switches tiny capacitors in or out. |
| Feedback counter | Counts oscillator cycles and sends the phase back to be compared. |

When the phase error stays close to zero, the loop is **locked**. The specifications that matter are how wide the frequency range is, how fast it locks, how much power it uses, how clean the output is (phase noise and jitter), and whether it still works across process, voltage and temperature (PVT).

## The three approaches

**Approach 1, low power.** A normal ADPLL needs a long TDC to measure a whole oscillator period. Here a phase predictor guesses where the next edge will land and a digital-to-time converter (DTC) shifts the reference to that point, so a short 32-stage TDC is enough. The loop locks in gears: coarse code prediction, frequency acquisition, phase alignment, then three narrower bandwidths. Lowest power and lowest jitter, slowest lock flag, narrowest range.

**Approach 2, triple-loop assisted wideband.** Three loops run one after another. An automatic frequency-calibration loop does a binary search for the coarse band, a counter-assisted PLL trims the frequency, and a sub-sampling PLL takes over for low noise once the phase is lined up. Widest range by far, 1.9 to 6.1 GHz. After lock only the smallest bank can follow temperature, which limits PVT robustness.

**Approach 3, machine-learning calibration assisted.** A small machine-learning layer around a standard ADPLL core. A learned model (linear regression, trained offline) sets the oscillator code in one step instead of searching. Q-learning picks the loop bandwidth. After lock, a drift detector and a background recalibration engine move the banks when temperature changes, without dropping lock. Fastest lock and the only design that passed all 100 PVT samples. There is no neural network; everything fits in small on-chip tables.

## PVT-100 robustness test

The same 100 samples (seed 2026) are used for all three designs, from `tb/pvt100_samples.v`:

| Parameter | Spread |
|---|---|
| Process: DCO frequency | σ 2.5 % |
| Process: DCO gain | σ 5 % |
| Process: TDC / DTC step size | σ 4 – 5 % |
| Supply at start | ±10 % |
| Temperature at start | −20 to 85 °C |
| Temperature change after lock | σ 8 °C, max ±25 °C |
| Supply change after lock | σ 0.5 % |

DCO temperature coefficient −100 ppm/°C and supply sensitivity 0.2 %/% are the same for every design. A sample **passes** if it locks at start, the lock flag never falls during the drift, and the frequency error stays within 2 ppm. Full comparison: [comparison/PVT100_COMPARISON.md](comparison/PVT100_COMPARISON.md).

## Repository map

```
ADPLL/
├── README.md                                   this file
├── demo-website/                               FYDP D presentation site (open index.html)
├── comparison/                                 three-approach charts, PVT-100 comparison, chart scripts
├── ADPLL_Approach1_DTC_Phase_Prediction_Low_Power/
├── ADPLL_Approach2_Triple_Loop_Assisted_Wideband/
└── ADPLL_Approach3_ML_Calibration_Assisted/
    ├── README.md            overview, marked schematic, marked waveform, console results with analysis
    ├── HOW_TO_RUN.md        step-by-step Vivado instructions (the package README)
    ├── rtl/                 synthesizable digital core, one module per block
    ├── models/              behavioural DCO, TDC, DTC, reference (and PVT sensors) + system top
    ├── tb/                  shared bench, one testbench per metric, tb_all_metrics (run all), PVT-100 samples
    ├── scripts/             create_project.tcl, run_metric.tcl, wave_lock.tcl, run_xsim, yosys check, plots
    ├── ml/                  (Approach 3) model training and PVT sample generator
    ├── docs/                architecture, power model, limitations, expected results, references, reports
    ├── figures/             marked schematic, marked waveform, console screenshots
    └── vivado_proj/         created by create_project.tcl
```

## Run any approach in Vivado

```tcl
cd C:/path/to/ADPLL_Approach3_ML_Calibration_Assisted     ;# a path without spaces
source scripts/create_project.tcl
launch_simulation
run all
```

`sim_1` prints all five metrics, both checks and the summary. `sim_wave` draws the clean lock waveform with markers. Details are in each folder's `HOW_TO_RUN.md`.

## FYDP C: on a real FPGA

The next phase puts the design on a **Basys 3 (Artix-7 XC7A35T)** board that drives a VGA display and streams results over USB-UART to the Vivado Tcl console. A GHz oscillator cannot be built from FPGA logic, so the oscillator becomes a numerically controlled model inside the FPGA. A stretch goal uses a real RF oscillator divided by 64 with two HMC434 prescalers before it reaches a Pmod pin. The [demo website](demo-website/) shows this plan.

## References

Paper references for each approach are in its `docs/REFERENCES.md`. Main sources: Yan et al., IEEE Access 2018 (Approach 1); Kang et al., Electronics 2024 (Approach 2); Staszewski et al., IEEE JSSC 2004 (ADPLL architecture).
