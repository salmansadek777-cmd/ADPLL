#!/usr/bin/env python3
"""Offline training of the two learned blocks of Approach 3 (run once, results are
pasted as parameters into the RTL; the chip keeps learning on-line afterwards).

 1) Learned DCO gain predictor (rtl/ml_dco_gain_predictor.v)
    Linear regression c_q4 = W0 + W1*xf/2^8 + W2*xT/2^8 + W3*xV/2^8 + W4*xf*xT/2^16 + W5*xf*xV/2^16
    fitted by least squares on a characterisation sweep of the NOMINAL DCO model
    (frequency 1.75-3.45 GHz, temperature -40..125 degC, supply -10..+10 %).
 2) RL loop-filter controller (rtl/ml_rl_filter_controller.v)
    Tabular Q-learning on a cycle-accurate phase-domain model of the same loop
    (same gears, same 2-cycle loop delay, TDC quantisation, white-FM DCO noise),
    episodes with random PVT (DCO gain +-15 %, TDC LSB +-10 %) and random
    hand-over frequency errors.  State/action/reward exactly as in the RTL.
Usage:  python ml/train_models.py        (needs numpy)
"""
import numpy as np
rng = np.random.default_rng(2026)

# ------------------------------------------------------------------ 1) DCO predictor
F_REF, F0, K_A, K_T = 100e6, 1.50e9, 1.0e6, 2.5e3
TC, KV = -100e-6, 0.2           # same sensitivities as the PVT testbench
X, Y = [], []
for f in np.linspace(1.75e9, 3.45e9, 35):
    for T in np.linspace(-40, 125, 12):
        for V in np.linspace(-10, 10, 9):
            s = (1 + TC * (T - 27)) * (1 + KV * V / 100)
            c = (f / s - F0 - K_T * 2048) / K_A        # acquisition LSBs, tracking bank at mid
            xf = round(f / F_REF * 256) - 6400
            xT = round(T) - 27
            xV = round(V / 0.25)
            X.append([1, xf / 256, xT / 256, xV / 256, xf * xT / 65536, xf * xV / 65536]); Y.append(16 * c)
X, Y = np.array(X), np.array(Y)
w, *_ = np.linalg.lstsq(X, Y, rcond=None)
W = [int(round(v)) for v in w]
res = X @ np.array(W) - Y
print("DCO predictor weights W0..W5 =", W)
print("  fit residual: rms %.3f, max %.3f acquisition LSB (1 LSB = 1 MHz)" % (np.sqrt(np.mean(res**2)) / 16, np.max(np.abs(res)) / 16))

# ------------------------------------------------------------------ 2) RL controller
GEARS = [(3, 7), (4, 9), (5, 11), (6, 13)]
HYST = 8
def bucket(m):            # m = mean |PHE| in Q16 cycles
    return 0 if m < 655 else 1 if m < 1966 else 2 if m < 6554 else 3
def episode(Q, eps, alpha=1/32, gamma=0.5, n_cyc=600):
    f = rng.uniform(1.8e9, 3.4e9)
    kg = rng.uniform(0.85, 1.15)                 # DCO gain error (normalisation is nominal)
    lsb = 4.0e-12 * rng.uniform(0.9, 1.1)
    T = 1 / f
    sig_T = np.sqrt(10 ** (-100 / 10) * (f / 2.4e9) ** 2 * 1e12 / f ** 3)   # per DCO cycle (s)
    fcw = f / F_REF
    sig_ph = np.sqrt(fcw) * sig_T * f            # cycles per ref period
    dy = rng.uniform(-0.004, 0.004)              # residual frequency error after hand-over
    th, R, I = 0.0, 0.0, 0.0
    trk = 0.0; phe_reg = 0.0
    gear, acc, m_prev, sp, ap, have = 0, 0.0, 1e9, 0, 0, False
    G = F_REF / K_T
    tot = 0.0
    for k in range(n_cyc):
        # DCO advances one reference period with the present tracking code
        th += fcw + dy + kg * trk * K_T / F_REF + sig_ph * rng.standard_normal()
        R += fcw
        frac = th - np.floor(th)
        q = np.floor((frac * T + 1.5e-12 * rng.standard_normal()) / lsb) * lsb / T  # TDC (1.5 ps noise)
        phe = R - (np.floor(th) + q)
        # loop filter uses the registered PHE (one cycle old) -> two-cycle loop delay
        a, r = GEARS[gear]
        u = phe_reg * G
        I += u / 2 ** r
        trk = I + u / 2 ** a
        phe_reg = phe
        pq = min(abs(phe) * 65536, 1048575); acc += pq; tot += pq
        if k % 8 == 7:
            m = acc / 8; acc = 0.0
            s = bucket(m) * 2 + (1 if m < m_prev else 0); m_prev = m
            rwd = -4096 if m > 65535 else -(int(m) >> 4)
            if have:
                tgt = rwd + max(Q[s]) / 2
                Q[sp][ap] += (tgt - Q[sp][ap]) * alpha
            cand = [g for g in (gear - 1, gear, gear + 1) if 0 <= g <= 3]
            if rng.random() < eps: a_new = int(rng.choice(cand))
            else:
                a_new = max(cand, key=lambda g: Q[s][g])
                if Q[s][a_new] <= Q[s][gear] + HYST: a_new = gear      # same hysteresis as the RTL
            gear, sp, ap, have = a_new, s, a_new, True
    return tot / n_cyc
Q = np.zeros((8, 4))
for ep in range(4000):
    episode(Q, eps=max(0.05, 0.5 * (1 - ep / 3000)), alpha=1/8)
# states never visited in training (mean |PHE| >= 0.1 cycle): prior = widest gear first
for s in range(8):
    if not Q[s].any(): Q[s] = [-1.0, -50.0, -100.0, -150.0]
score = np.mean([episode(Q.copy(), 0.0) for _ in range(100)]) / 65536
print("RL Q-table (rows = state {bucket,trend}, columns = gear 0..3):")
for s in range(8): print("  s=%d" % s, " ".join("%7.1f" % v for v in Q[s]))
print("  greedy policy mean |PHE| = %.4f cycle" % score)
qi = [int(max(-32768, min(32767, round(v)))) for v in Q.flatten()]
hexs = "".join("%04x" % (v & 0xFFFF) for v in reversed(qi))
print("Q_INIT = 512'h" + hexs)
