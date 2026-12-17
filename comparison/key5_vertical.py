import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from docx import Document
from docx.shared import Inches, Pt
from docx.enum.text import WD_ALIGN_PARAGRAPH
OUT = "/mnt/project-files/comparison/three_approaches/"
COL = ["#257de0", "#f47230", "#2e9e5b"]
NAMES = ["Approach 1 (low-power DTC-assisted)", "Approach 2 (wideband triple-loop)", "Approach 3 (ML-assisted)"]
cats = ["Frequency\ntuning range", "Power\nconsumption", "Phase noise\n& jitter", "Locking &\nsettling time", "PVT\nrobustness"]
# raw values: span GHz (hi), power mW (lo), rms jitter ps (lo), settle max us (lo), PVT-100 passed (hi)
raw = [[0.55, 4.00, 0.832, 8.63, 99], [4.20, 10.28, 1.222, 3.05, 80], [1.60, 13.83, 1.766, 0.45, 100]]
kind = ["hi", "lo", "lo", "lo", "hi"]
lab = [["1.50–\n2.05 GHz", "4.00 mW", "0.83 ps\n-43.4 dBc", "8.63 µs", "99/100"],
       ["1.90–\n6.10 GHz", "10.28 mW", "1.22 ps\n-34.4 dBc", "3.05 µs", "80/100"],
       ["1.80–\n3.40 GHz", "13.83 mW", "1.77 ps\n-34.5 dBc", "0.45 µs", "100/100"]]
sc = [[0] * 5 for _ in range(3)]
for j in range(5):
    col = [raw[a][j] for a in range(3)]
    for a in range(3):
        sc[a][j] = 100 * (col[a] / max(col) if kind[j] == "hi" else min(col) / col[a])
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 11})
fig, ax = plt.subplots(figsize=(13, 6.8), dpi=300)
w = 0.26
for a in range(3):
    xs = [j + (a - 1) * (w + 0.015) for j in range(5)]
    bars = ax.bar(xs, sc[a], w, color=COL[a], label=NAMES[a], zorder=3)
    for b, t in zip(bars, lab[a]):
        ax.text(b.get_x() + w / 2, b.get_height() + 1.2, t, ha="center", va="bottom", fontsize=8.0, linespacing=1.05,
                fontweight="bold", color="#191919")
ax.set_xticks(range(5)); ax.set_xticklabels(cats, fontsize=11)
ax.set_ylabel("Relative performance (%)  [100 = best approach]")
ax.set_ylim(0, 122); ax.grid(axis="y", color="#e6e6e6", zorder=0)
for s in ("top", "right"): ax.spines[s].set_visible(False)
ax.set_title("ADPLL Approach 1 vs 2 vs 3: key performance metrics", fontsize=14, fontweight="bold", loc="left", pad=34)
ax.legend(loc="lower left", bbox_to_anchor=(0, 1.0), ncol=3, frameon=False, fontsize=9.6, handlelength=1.1)
fig.text(0.01, 0.01,
         "Labels are the actual Vivado results. Tuning range: closed-loop span (wider is better). Power: model estimate at the operating point "
         "(A1 1.8, A2 3.5, A3 2.4 GHz).\nPhase noise & jitter: RMS jitter and integrated phase noise (10 kHz–10 MHz) at the operating point. "
         "Locking & settling: worst settling time of 200 runs. PVT: samples in spec after drift (of 100).",
         fontsize=8.2, color="#666666")
fig.tight_layout(rect=(0, 0.07, 1, 1))
png = OUT + "key_metrics_vertical_3approaches.png"
fig.savefig(png, dpi=300, facecolor="white")
doc = Document(); doc.styles["Normal"].font.name = "Calibri"; doc.styles["Normal"].font.size = Pt(11)
doc.add_heading("ADPLL Approach 1 vs 2 vs 3: key performance metrics", level=1)
doc.add_picture(png, width=Inches(6.5)); doc.paragraphs[-1].alignment = WD_ALIGN_PARAGRAPH.CENTER
cap = doc.add_paragraph(); r = cap.add_run("Figure 1. "); r.bold = True
cap.add_run("Five key metrics of the three ADPLL approaches from the latest Vivado runs. Each metric is scaled so the best "
            "approach reaches 100%; the actual value is printed above each bar. Power is an activity-model estimate.")
rows = [("Metric", "Approach 1", "Approach 2", "Approach 3", "Best"),
        ("Frequency tuning range", "1.50-2.05 GHz", "1.90-6.10 GHz", "1.80-3.40 GHz", "A2"),
        ("Power (estimate)", "4.00 mW @1.8 GHz", "10.28 mW @3.5 GHz", "13.83 mW @2.4 GHz", "A1"),
        ("Phase noise & jitter", "-43.41 dBc, 0.832 ps", "-34.42 dBc, 1.222 ps", "-34.50 dBc, 1.766 ps", "A1"),
        ("Settling mean / max", "4.99 / 8.63 µs", "1.80 / 3.05 µs", "0.22 / 0.45 µs", "A3"),
        ("Lock flag mean / max", "16.31 / 22.88 µs", "2.56 / 3.54 µs", "0.51 / 0.76 µs", "A3"),
        ("PVT robustness (100 samples)", "99/100", "80/100", "100/100", "A3")]
t = doc.add_table(rows=len(rows), cols=5); t.style = "Light Grid Accent 1"
for i, row in enumerate(rows):
    for j, v in enumerate(row):
        t.cell(i, j).text = v
        if i == 0: t.cell(i, j).paragraphs[0].runs[0].bold = True
doc.save(OUT + "ADPLL_key_metrics_vertical_3approaches.docx")
