"""Clustered bar charts comparing Approach 1, 2 and 3 (latest Vivado sim_1 run-all results)."""
import math, os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from docx import Document
from docx.shared import Inches, Pt
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.section import WD_ORIENT

OUT = "/mnt/project-files/comparison/three_approaches/"
COL = ["#257de0", "#f47230", "#2e9e5b"]
NAMES = ["Approach 1 (low-power DTC-assisted)", "Approach 2 (wideband triple-loop)", "Approach 3 (ML-assisted)"]
INK, INK2, GRID = "#191919", "#666666", "#e6e6e6"
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 11, "axes.edgecolor": "#bbbbbb",
                     "xtick.color": INK, "ytick.color": INK2})

def fom(j, p): return 10 * math.log10((j * 1e-12) ** 2 * p)
JIT = [0.832, 1.222, 1.766]; PWR = [4.00, 10.28, 13.83]
FOM = [fom(j, p) for j, p in zip(JIT, PWR)]
OP = ["1.827 GHz", "3.5 GHz", "2.4 GHz"]

# ---------------- per-metric clustered charts (actual values)
charts = [
 dict(file="01_frequency_range", title="Closed-loop frequency range", unit="GHz",
      groups=["Lower edge", "Upper edge", "Tuning span"], v=[[1.50, 2.05, 0.55], [1.90, 6.10, 4.20], [1.80, 3.40, 1.60]],
      fmt="{:.2f}", note="Wider span is better"),
 dict(file="02_frequency_error", title="Worst steady-state frequency error", unit="ppm",
      groups=["Worst |error| (metric 1)"], v=[[0.069], [0.088], [0.440]], fmt="{:.3f}", note="Lower is better (limit 2 ppm)"),
 dict(file="03_lock_time", title="Settling and lock-flag time (200 random channels)", unit="µs",
      groups=["Settle mean", "Settle max", "Lock flag mean", "Lock flag max"],
      v=[[4.99, 8.63, 16.31, 22.88], [1.80, 3.05, 2.56, 3.54], [0.22, 0.45, 0.51, 0.76]], fmt="{:.2f}", note="Lower is better"),
 dict(file="04_power", title="Estimated power (activity model, not a measurement)", unit="mW",
      groups=["Lower band edge", "Operating point", "Upper band edge"],
      v=[[3.77, 4.00, 4.19], [8.81, 10.28, 12.81], [12.78, 13.83, 15.58]], fmt="{:.2f}",
      note="Lower is better. A1 1.5/1.8/2.05 GHz, A2 1.9/3.5/6.1 GHz, A3 1.8/2.4/3.4 GHz"),
 dict(file="05_integrated_phase_noise", title="Integrated phase noise, 10 kHz to 10 MHz", unit="dBc",
      groups=["Operating point", "Lower band edge", "Upper band edge"],
      v=[[-43.41, -44.66, -42.99], [-34.42, -34.11, -32.33], [-34.50, -37.12, -31.82]], fmt="{:.2f}",
      note="More negative is better. Operating point: A1 1.827, A2 3.5, A3 2.4 GHz"),
 dict(file="06_rms_jitter", title="RMS jitter at the operating point", unit="ps",
      groups=["RMS jitter"], v=[[j] for j in JIT], fmt="{:.3f}", note="Lower is better"),
 dict(file="07_spot_phase_noise", title="Spot phase noise at the operating point", unit="dBc/Hz",
      groups=["L(100 kHz)", "L(1 MHz)"], v=[[-100.8, -118.0], [-113.5, -109.3], [-110.5, -104.2]], fmt="{:.1f}",
      note="More negative is better"),
 dict(file="08_verification", title="Robustness: share of samples or runs passed", unit="Passed (%)",
      groups=["PVT-100 after drift", "Race / async start (40)", "Fault injection (3)"],
      v=[[99, 100, 100], [80, 100, 100], [100, 100, 100]], fmt="{:.0f}%", ylim=(0, 115),
      note="Higher is better. Metric 5 PVT: A1 99/100, A2 80/100, A3 100/100"),
 dict(file="09_fom", title="Jitter-power figure of merit (derived)", unit="dB",
      groups=["FoM = 10·log10(σ² · P / 1 mW)"], v=[[f] for f in FOM], fmt="{:.1f}",
      note="More negative is better. From simulated jitter and estimated power"),
]

def draw(c):
    n = len(c["groups"]); k = 3
    fig, ax = plt.subplots(figsize=(8.6, 4.9), dpi=300)
    w = 0.26 if n > 1 else 0.22
    vals = [x for row in c["v"] for x in row]; span = max(abs(x) for x in vals)
    for a in range(k):
        xs = [i + (a - 1) * (w + 0.015) for i in range(n)]
        bars = ax.bar(xs, c["v"][a], width=w, color=COL[a], label=NAMES[a], zorder=3)
        for b, val in zip(bars, c["v"][a]):
            neg = val < 0
            ax.text(b.get_x() + w / 2, val + (-0.015 if neg else 0.015) * span, c["fmt"].format(val),
                    ha="center", va="top" if neg else "bottom", fontsize=8.5, fontweight="bold", color=INK, zorder=4)
    ax.set_xticks(range(n)); ax.set_xticklabels(c["groups"]); ax.set_ylabel(c["unit"])
    ax.axhline(0, color="#888888", lw=1, zorder=2); ax.grid(axis="y", color=GRID, lw=0.8, zorder=0)
    for s in ("top", "right"): ax.spines[s].set_visible(False)
    if c.get("ylim"): ax.set_ylim(*c["ylim"])
    elif all(x <= 0 for x in vals): ax.set_ylim(min(vals) * 1.12, 0)
    else: ax.set_ylim(0, max(vals) * 1.16)
    if n == 1: ax.set_xlim(-0.7, 0.7)
    fig.suptitle(c["title"], x=0.06, ha="left", fontsize=14, fontweight="bold", color=INK, y=0.985)
    ax.set_title(c["note"], loc="left", fontsize=9, color=INK2, pad=30)
    ax.legend(loc="lower left", bbox_to_anchor=(0, 1.0), ncol=3, frameon=False, fontsize=8.6, handlelength=1.1)
    fig.tight_layout()
    p = OUT + c["file"] + ".png"; fig.savefig(p, dpi=300, facecolor="white"); plt.close(fig); return p

# ---------------- one chart with every metric (relative score, actual value as label)
M = [
 ("Tuning span", "higher is better", "hi", [0.55, 4.20, 1.60], ["1.50–2.05 GHz", "1.90–6.10 GHz", "1.80–3.40 GHz"]),
 ("Worst frequency error", "lower is better", "lo", [0.069, 0.088, 0.440], ["0.069 ppm", "0.088 ppm", "0.440 ppm"]),
 ("Settling time, mean", "lower is better", "lo", [4.99, 1.80, 0.22], ["4.99 µs", "1.80 µs", "0.22 µs"]),
 ("Settling time, max", "lower is better", "lo", [8.63, 3.05, 0.45], ["8.63 µs", "3.05 µs", "0.45 µs"]),
 ("Lock flag time, mean", "lower is better", "lo", [16.31, 2.56, 0.51], ["16.31 µs", "2.56 µs", "0.51 µs"]),
 ("Lock flag time, max", "lower is better", "lo", [22.88, 3.54, 0.76], ["22.88 µs", "3.54 µs", "0.76 µs"]),
 ("Power at operating point (estimate)", "lower is better", "lo", PWR, ["4.00 mW", "10.28 mW", "13.83 mW"]),
 ("Integrated phase noise", "more negative is better", "db", [-43.41, -34.42, -34.50], ["-43.41 dBc", "-34.42 dBc", "-34.50 dBc"]),
 ("RMS jitter", "lower is better", "lo", JIT, ["0.832 ps", "1.222 ps", "1.766 ps"]),
 ("Phase noise at 100 kHz", "more negative is better", "db", [-100.8, -113.5, -110.5], ["-100.8 dBc/Hz", "-113.5 dBc/Hz", "-110.5 dBc/Hz"]),
 ("Phase noise at 1 MHz", "more negative is better", "db", [-118.0, -109.3, -104.2], ["-118.0 dBc/Hz", "-109.3 dBc/Hz", "-104.2 dBc/Hz"]),
 ("PVT-100 after drift", "higher is better", "hi", [99, 80, 100], ["99/100", "80/100", "100/100"]),
 ("Race and fault checks", "higher is better", "hi", [43, 43, 43], ["40/40, 3/3", "40/40, 3/3", "40/40, 3/3"]),
 ("FoM (derived)", "more negative is better", "db", FOM, [f"{f:.1f} dB" for f in FOM]),
]
def score(kind, v):
    if kind == "hi": m = max(v); return [x / m for x in v]
    if kind == "lo": m = min(v); return [m / x for x in v]
    m = min(v); return [10 ** (-(x - m) / 10) for x in v]

def all_chart():
    n = len(M)
    fig, ax = plt.subplots(figsize=(11.5, 15), dpi=300)
    h, gap = 0.26, 0.02
    for i, (name, d, kind, v, lab) in enumerate(M):
        for a, s in enumerate(score(kind, v)):
            y = i + (a - 1) * (h + gap)
            ax.barh(y, s * 100, height=h, color=COL[a], zorder=3)
            ax.text(s * 100 + 1.0, y, lab[a], va="center", ha="left", fontsize=8.6, color=INK, zorder=4)
    ax.set_yticks(range(n)); ax.set_yticklabels([f"{m[0]}\n({m[1]})" for m in M], fontsize=10, color=INK)
    ax.invert_yaxis(); ax.set_xlim(0, 132); ax.set_xticks([0, 20, 40, 60, 80, 100])
    ax.set_xlabel("Relative score (%): 100 = the best approach for that metric", color=INK)
    ax.grid(axis="x", color=GRID, lw=0.8, zorder=0); ax.axvline(100, color="#999999", lw=1, ls="--", zorder=2)
    for s in ("top", "right"): ax.spines[s].set_visible(False)
    for a in range(3): ax.bar(0, 0, color=COL[a], label=NAMES[a])
    ax.legend(loc="lower left", bbox_to_anchor=(0, 1.0), ncol=3, frameon=False, fontsize=10, handlelength=1.2)
    fig.suptitle("Approach 1 vs Approach 2 vs Approach 3: all performance metrics", x=0.02, ha="left",
                 fontsize=15, fontweight="bold", color=INK, y=0.995)
    fig.text(0.02, 0.972, "Each metric is scaled so the best approach reaches 100%; the label is the actual value. "
             "dB values are compared as power ratios.\nOperating point: A1 1.827 GHz, A2 3.5 GHz, A3 2.4 GHz. "
             "Power is a model estimate; FoM = 10·log10(jitter² · P / 1 mW) is derived from jitter and power.",
             fontsize=9.3, color=INK2, va="top")
    fig.tight_layout(rect=(0, 0, 1, 0.955))
    p = OUT + "all_metrics_three_approaches.png"; fig.savefig(p, dpi=300, facecolor="white"); plt.close(fig); return p

main = all_chart()
pngs = [draw(c) for c in charts]

doc = Document()
st = doc.styles["Normal"]; st.font.name = "Calibri"; st.font.size = Pt(11)
doc.add_heading("ADPLL Approaches 1, 2 and 3: performance comparison", level=1)
doc.add_paragraph("All numbers are from the latest Vivado xsim run-all (sim_1, tb_all_metrics) of each approach, "
                  "with metric 5 on the same 100 PVT samples. The three designs run at different operating points "
                  "(A1 1.827 GHz, A2 3.5 GHz, A3 2.4 GHz). Power is an activity-model estimate, and the FoM is "
                  "derived from jitter and power, not measured on its own.")
doc.add_picture(main, width=Inches(6.3)); doc.paragraphs[-1].alignment = WD_ALIGN_PARAGRAPH.CENTER
cap = doc.add_paragraph(); r = cap.add_run("Figure 1. "); r.bold = True
cap.add_run("Every metric in one clustered chart. Each metric is scaled so the best approach scores 100%; the actual value is printed beside each bar.")
for i, (c, p) in enumerate(zip(charts, pngs), 2):
    doc.add_picture(p, width=Inches(6.3)); doc.paragraphs[-1].alignment = WD_ALIGN_PARAGRAPH.CENTER
    cap = doc.add_paragraph(); r = cap.add_run(f"Figure {i}. "); r.bold = True; cap.add_run(c["title"] + ". " + c["note"] + ".")
doc.add_heading("Summary table", level=2)
rows = [("Metric", "Approach 1", "Approach 2", "Approach 3", "Best"),
        ("Frequency range (GHz)", "1.50-2.05 (0.55)", "1.90-6.10 (4.20)", "1.80-3.40 (1.60)", "A2"),
        ("Worst frequency error (ppm)", "0.069", "0.088", "0.440", "A1"),
        ("Settle mean / max (µs)", "4.99 / 8.63", "1.80 / 3.05", "0.22 / 0.45", "A3"),
        ("Lock flag mean / max (µs)", "16.31 / 22.88", "2.56 / 3.54", "0.51 / 0.76", "A3"),
        ("Power, estimate (mW)", "4.00 @1.8 GHz", "10.28 @3.5 GHz", "13.83 @2.4 GHz", "A1"),
        ("Integrated phase noise (dBc)", "-43.41", "-34.42", "-34.50", "A1"),
        ("RMS jitter (ps)", "0.832", "1.222", "1.766", "A1"),
        ("L(100 kHz) (dBc/Hz)", "-100.8", "-113.5", "-110.5", "A2"),
        ("L(1 MHz) (dBc/Hz)", "-118.0", "-109.3", "-104.2", "A1"),
        ("PVT-100 after drift", "99/100 (FAIL)", "80/100 (FAIL)", "100/100 (PASS)", "A3"),
        ("Race / fault checks", "40/40, 3/3", "40/40, 3/3", "40/40, 3/3", "equal"),
        ("FoM, derived (dB)", *[f"{f:.1f}" for f in FOM], "A1")]
t = doc.add_table(rows=len(rows), cols=5); t.style = "Light Grid Accent 1"
for ri, row in enumerate(rows):
    for ci, v in enumerate(row):
        t.cell(ri, ci).text = v
        if ri == 0: t.cell(ri, ci).paragraphs[0].runs[0].bold = True
doc.save(OUT + "ADPLL_three_approaches_comparison_charts.docx")
print([round(f, 1) for f in FOM])
