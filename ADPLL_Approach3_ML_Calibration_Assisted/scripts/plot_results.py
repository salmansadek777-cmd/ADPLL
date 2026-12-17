#!/usr/bin/env python3
"""Plots the CSV files written by the testbenches (optional, needs matplotlib).
   python scripts/plot_results.py <folder containing the CSV files>
   metric2_lock_times.csv  -> lock-time scatter
   metric4_psd_2p4GHz.csv  -> phase-noise spectrum
   metric5_pvt100.csv      -> PVT-100 results, background ML layer on vs off"""
import csv, os, sys
import matplotlib.pyplot as plt

d = sys.argv[1] if len(sys.argv) > 1 else "."
f2 = os.path.join(d, "metric2_lock_times.csv")
if os.path.exists(f2):
    rows = [r for r in csv.DictReader(open(f2)) if r["locked"] == "1"]
    plt.figure(figsize=(7, 4))
    plt.scatter([float(r["f_set_ghz"]) for r in rows], [float(r["t_settle_us"]) for r in rows],
                s=8, facecolors="none", edgecolors="C0", label="settling time")
    plt.scatter([float(r["f_set_ghz"]) for r in rows], [float(r["t_lock_us"]) for r in rows],
                s=4, c="C1", label="lock flag")
    plt.xlabel("Set frequency (GHz)"); plt.ylabel("Time (us)")
    plt.title("Lock time vs set frequency (%d runs)" % len(rows)); plt.legend(); plt.grid(alpha=.3)
    plt.tight_layout(); plt.savefig(os.path.join(d, "fig_lock_time.png"), dpi=150)
f4 = os.path.join(d, "metric4_psd_2p4GHz.csv")
if os.path.exists(f4):
    rows = list(csv.DictReader(open(f4)))
    plt.figure(figsize=(7, 4))
    plt.semilogx([float(r["offset_hz"]) for r in rows], [float(r["L_dBc_per_Hz"]) for r in rows])
    plt.axvspan(1e4, 1e7, alpha=.08, label="IPN band 10 kHz-10 MHz")
    plt.xlabel("Offset frequency (Hz)"); plt.ylabel("Phase noise (dBc/Hz)")
    plt.title("Simulated phase noise at 2.4 GHz"); plt.legend(); plt.grid(alpha=.3, which="both")
    plt.tight_layout(); plt.savefig(os.path.join(d, "fig_phase_noise.png"), dpi=150)
f5 = os.path.join(d, "metric5_pvt100.csv")
if os.path.exists(f5):
    on, off, cur = [], [], None
    for line in open(f5):
        if line.startswith("sample"): cur = on; continue
        if line.startswith("#"): cur = off; continue
        v = line.strip().split(",")
        if len(v) == 9 and cur is not None: cur.append(v)
    plt.figure(figsize=(8, 4))
    for rows, lab, c, m in ((on, "ML layer ON", "C2", "o"), (off, "ML layer OFF", "C3", "x")):
        if rows:
            plt.scatter([int(r[0]) for r in rows], [float(r[5]) for r in rows], c=c, marker=m, s=18,
                        label="%s: %d/%d pass" % (lab, sum(int(r[8]) for r in rows), len(rows)))
    plt.axhline(100, color="k", lw=0.8, ls="--")
    plt.xlabel("PVT sample"); plt.ylabel("largest tracking-bank use (% of half range)")
    plt.title("100 PVT samples + drift: tracking-bank use"); plt.legend(loc="lower right"); plt.grid(alpha=.3)
    plt.tight_layout(); plt.savefig(os.path.join(d, "fig_pvt100.png"), dpi=150)
print("plots written to", os.path.abspath(d))
