#!/usr/bin/env python3
"""Plots the CSV files written by the testbenches (optional, needs matplotlib).
   python scripts/plot_results.py <folder containing the CSV files>
   metric2_lock_times.csv  -> Fig.15-style lock-time scatter
   metric4_psd_1p827GHz.csv  -> Fig.12-style phase-noise spectrum"""
import csv, os, sys
import matplotlib.pyplot as plt

d = sys.argv[1] if len(sys.argv) > 1 else "."
f2 = os.path.join(d, "metric2_lock_times.csv")
if os.path.exists(f2):
    rows = [r for r in csv.DictReader(open(f2)) if r["locked"] == "1"]
    plt.figure(figsize=(7, 4))
    plt.scatter([float(r["target_ghz"]) for r in rows], [float(r["t_settle_us"]) for r in rows],
                s=8, facecolors="none", edgecolors="C0", label="settling time")
    plt.scatter([float(r["target_ghz"]) for r in rows], [float(r["t_lock_us"]) for r in rows],
                s=4, c="C1", label="lock flag")
    plt.xlabel("Target frequency (GHz)"); plt.ylabel("Time (us)")
    plt.title("Lock time vs target (%d runs)" % len(rows)); plt.legend(); plt.grid(alpha=.3)
    plt.tight_layout(); plt.savefig(os.path.join(d, "fig_lock_time.png"), dpi=150)
f4 = os.path.join(d, "metric4_psd_1p827GHz.csv")
if os.path.exists(f4):
    rows = list(csv.DictReader(open(f4)))
    plt.figure(figsize=(7, 4))
    plt.semilogx([float(r["offset_hz"]) for r in rows], [float(r["L_dBc_per_Hz"]) for r in rows])
    plt.axvspan(1e4, 1e7, alpha=.08, label="IPN band 10 kHz-10 MHz")
    plt.xlabel("Offset frequency (Hz)"); plt.ylabel("Phase noise (dBc/Hz)")
    plt.title("Simulated phase noise at 1.827 GHz"); plt.legend(); plt.grid(alpha=.3, which="both")
    plt.tight_layout(); plt.savefig(os.path.join(d, "fig_phase_noise.png"), dpi=150)
print("plots written to", os.path.abspath(d))
