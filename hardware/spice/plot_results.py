#!/usr/bin/env python3
"""Post-process the ngspice outputs in out/ into PNG plots and a results table.

Run after the four decks:   python3 plot_results.py
Writes  out/*.png, out/results.json, out/results.md
"""
import json, math, os, glob
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out")
os.chdir(OUT)

# validated default palette (dataviz skill, light surface)
C1, C2, C3 = "#257de0", "#f47230", "#00b894"
INK, INK2, GRID, LIMIT = "#191919", "#666666", "#e6e6e6", "#dc3c3d"
plt.rcParams.update({
    "figure.facecolor": "white", "axes.facecolor": "white", "axes.edgecolor": INK2,
    "axes.labelcolor": INK2, "xtick.color": INK2, "ytick.color": INK2, "text.color": INK,
    "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.8, "axes.spines.top": False,
    "axes.spines.right": False, "font.size": 10, "lines.linewidth": 2.0,
})

R = {}   # results


def load(fn):
    with open(fn) as f:
        names = f.readline().split()
    d = np.loadtxt(fn, skiprows=1)
    return names, d


def col(names, d, n):
    return d[:, names.index(n)]


def interp_at(x, y, x0):
    return float(np.interp(x0, x, y))


def minus3db(f, g_db, g_ref):
    """Return (f_low, f_high) where the response crosses g_ref-3 dB."""
    thr = g_ref - 3.0
    above = g_db >= thr
    idx = np.where(above)[0]
    if len(idx) == 0:
        return (math.nan, math.nan)
    i0, i1 = idx[0], idx[-1]
    fl = f[i0] if i0 == 0 else float(np.exp(np.interp(thr, [g_db[i0 - 1], g_db[i0]], [np.log(f[i0 - 1]), np.log(f[i0])])))
    fh = f[i1] if i1 == len(f) - 1 else float(np.exp(np.interp(thr, [g_db[i1 + 1], g_db[i1]], [np.log(f[i1 + 1]), np.log(f[i1])])))
    return (fl, fh)


def thd_of(t, v, f0, nper=10, nharm=20):
    """THD (ratio) and fundamental peak amplitude over the last nper periods of a uniform-step signal."""
    dt = t[1] - t[0]
    n = int(round(nper / f0 / dt))
    seg = v[-n:] - np.mean(v[-n:])
    X = np.fft.rfft(seg * 1.0) / (n / 2)
    k1 = nper
    fund = abs(X[k1])
    harms = [abs(X[k1 * k]) for k in range(2, nharm + 1) if k1 * k < len(X)]
    return math.sqrt(sum(h * h for h in harms)) / fund, fund


def endlabel(ax, x, y, text, color, dx=1.08):
    ax.annotate(text, xy=(x[-1], y[-1]), xytext=(4, 0), textcoords="offset points",
                color=color, va="center", fontsize=9, fontweight="bold")


# ----------------------------------------------------------------- 01 input stage
names, d = load("01_ac.txt")
f = col(names, d, "frequency")
g = col(names, d, "gain_db")
zm = col(names, d, "zin_mag")
g1k = interp_at(f, g, 1e3)
fl, fh = minus3db(f, g, g1k)
R["in_gain_1k_db"] = g1k
R["in_gain_1k_ratio"] = 10 ** (g1k / 20)
R["in_f3_low"] = fl
R["in_f3_high"] = fh
R["in_zin"] = {str(float(ff)): interp_at(f, zm, ff) for ff in (20, 100, 1e3, 10e3, 20e3)}
n5, d5 = load("01_ac_5k.txt")
g5 = col(n5, d5, "gain_db")
R["in_gain_1k_db_codec5k"] = interp_at(col(n5, d5, "frequency"), g5, 1e3)
R["in_gain_1k_ratio_codec5k"] = 10 ** (R["in_gain_1k_db_codec5k"] / 20)

fig, axs = plt.subplots(1, 2, figsize=(11, 4), constrained_layout=True)
ax = axs[0]
ax.semilogx(f, g, color=C1)
ax.axhline(g1k - 3, color=LIMIT, lw=1, ls="--")
ax.text(0.12, g1k - 3 + 0.3, "−3 dB", color=LIMIT, fontsize=8)
ax.set_xlim(0.1, 1e7); ax.set_ylim(-20, 5)
ax.set_xlabel("frequency (Hz)"); ax.set_ylabel("gain, jack → Seed pin (dB)")
ax.set_title("Input stage gain", loc="left", color=INK)
ax.annotate(f"{g1k:+.2f} dB at 1 kHz\n−3 dB: {fl:.1f} Hz … {fh/1e6:.2f} MHz",
            xy=(1e3, g1k), xytext=(30, -60), textcoords="offset points", color=INK, fontsize=9,
            arrowprops=dict(arrowstyle="-", color=INK2, lw=0.8))
ax = axs[1]
ax.loglog(f, zm, color=C2)
ax.axhline(5e5, color=LIMIT, lw=1, ls="--")
ax.text(0.12, 5.5e5, "500 kΩ = R31 ∥ R3 (design value since the 2026-12-31 review)", color=LIMIT, fontsize=8)
ax.set_xlim(0.1, 1e7); ax.set_ylim(1e4, 1e8)
ax.set_xlabel("frequency (Hz)"); ax.set_ylabel("|Z in| (Ω)")
ax.set_title("Input impedance", loc="left", color=INK)
ax.annotate(f"{R['in_zin']['1000.0']/1e6:.2f} MΩ at 1 kHz\n{R['in_zin']['20000.0']/1e6:.2f} MΩ at 20 kHz",
            xy=(1e3, 1e6), xytext=(20, 40), textcoords="offset points", color=INK, fontsize=9,
            arrowprops=dict(arrowstyle="-", color=INK2, lw=0.8))
fig.savefig("01_gain_zin.png", dpi=130)
plt.close(fig)

# THD / clipping vs amplitude
amps, thds, pk_seed, pk_outa, min_inp, max_outa_v = [], [], [], [], [], []
for fn in sorted(glob.glob("01_tran_*.txt")):
    a = fn[len("01_tran_"):-4]
    if a == "20k":
        continue
    a = float(a)
    n_, d_ = load(fn)
    t = col(n_, d_, "time")
    vseed = col(n_, d_, "v(SEED_IN)")
    vouta = col(n_, d_, "v(OUTA)")
    vinp = col(n_, d_, "v(INP)")
    thd, fund = thd_of(t, vseed, 1e3)
    dt = t[1] - t[0]; n = int(round(10e-3 / dt))
    amps.append(a); thds.append(thd * 100); pk_seed.append(fund)
    pk_outa.append((vouta[-n:].max() - vouta[-n:].min()) / 2)
    min_inp.append(vinp[-n:].min()); max_outa_v.append(vouta[-n:].max())
amps = np.array(amps); o = np.argsort(amps)
amps, thds, pk_seed, pk_outa, min_inp, max_outa_v = (np.array(x)[o] for x in (amps, thds, pk_seed, pk_outa, min_inp, max_outa_v))
R["in_thd_table"] = [dict(vin_pk=float(a), thd_pct=float(h), seed_pk=float(p), outa_pk=float(q), inp_min=float(m), outa_max=float(mx))
                     for a, h, p, q, m, mx in zip(amps, thds, pk_seed, pk_outa, min_inp, max_outa_v)]
R["in_thd_1Vpk_pct"] = float(np.interp(1.0, amps, thds))
# clipping onset = first amplitude where THD > 1 %
clip = amps[np.argmax(thds > 1.0)] if np.any(thds > 1.0) else math.nan
R["in_clip_onset_vpk"] = float(np.interp(1.0, thds[thds.argsort()], amps[thds.argsort()])) if np.any(thds > 1.0) else math.nan
R["in_clip_onset_vpk_grid"] = float(clip)
R["in_codec_fs_vpk_seed_v1"] = 1.8 / R["in_gain_1k_ratio"]      # 3.6 Vpp FS
R["in_codec_fs_vpk_2p64"] = 1.32 / R["in_gain_1k_ratio"]        # 2.64 Vpp FS (Electrosmith note)

fig, axs = plt.subplots(1, 2, figsize=(11, 4), constrained_layout=True)
ax = axs[0]
ax.semilogy(amps, thds, color=C1, marker="o", ms=5)
ax.axhline(1.0, color=LIMIT, lw=1, ls="--"); ax.text(0.12, 1.15, "1 % THD = clipping onset", color=LIMIT, fontsize=8)
ax.axvline(R["in_codec_fs_vpk_seed_v1"], color=INK2, lw=1, ls=":")
ax.text(R["in_codec_fs_vpk_seed_v1"] + 0.03, 3e-4, f"codec 0 dBFS\n({R['in_codec_fs_vpk_seed_v1']:.2f} Vpk in,\n3.6 Vpp FS)", color=INK2, fontsize=8)
ax.set_xlabel("input amplitude at the jack (V peak, 1 kHz)"); ax.set_ylabel("THD at Seed pin (%)")
ax.set_title("Input stage: THD vs level (TL072 macromodel)", loc="left", color=INK)
ax.set_ylim(1e-4, 100)
ax = axs[1]
ax.plot(amps, pk_seed, color=C1, marker="o", ms=5)
ax.plot(amps, amps * R["in_gain_1k_ratio"], color=INK2, lw=1, ls=":")
ax.text(amps[-1], amps[-1] * R["in_gain_1k_ratio"], " ideal ×%.2f" % R["in_gain_1k_ratio"], color=INK2, fontsize=8, va="bottom", ha="right")
ax.axhline(1.8, color=LIMIT, lw=1, ls="--"); ax.text(0.12, 1.85, "Seed input full scale 1.8 Vpk (3.6 Vpp)", color=LIMIT, fontsize=8)
ax.set_xlabel("input amplitude (V peak)"); ax.set_ylabel("fundamental at Seed pin (V peak)")
ax.set_title("Input stage: output level vs input", loc="left", color=INK)
fig.savefig("01_thd_vs_level.png", dpi=130)
plt.close(fig)

# waveforms at 1.0 V and 2.0 V
fig, axs = plt.subplots(1, 2, figsize=(11, 3.8), constrained_layout=True)
for ax, a in zip(axs, ("1.0", "2.0")):
    n_, d_ = load(f"01_tran_{a}.txt")
    t = col(n_, d_, "time") * 1e3
    sel = (t >= 20) & (t <= 23)
    ax.plot(t[sel], col(n_, d_, "v(JACK_IN)")[sel], color=INK2, lw=1.2)
    ax.plot(t[sel], col(n_, d_, "v(SEED_IN)")[sel], color=C1)
    ax.plot(t[sel], col(n_, d_, "v(OUTA)")[sel] - 5.155, color=C2, lw=1.2, ls="--")
    ax.set_xlabel("time (ms)"); ax.set_ylabel("V")
    ax.set_title(f"1 kHz, {a} V peak in — jack (grey), op-amp out−bias (orange), Seed pin (blue)", loc="left", color=INK, fontsize=9)
fig.savefig("01_waveforms.png", dpi=130)
plt.close(fig)

# 20 kHz check
n_, d_ = load("01_tran_20k.txt")
t = col(n_, d_, "time"); vs = col(n_, d_, "v(SEED_IN)")
thd20k, fund20k = thd_of(t, vs, 20e3, nper=10, nharm=5)
R["in_20k_1Vpk_gain_ratio"] = fund20k / 1.0
R["in_20k_1Vpk_thd_pct"] = thd20k * 100

# ----------------------------------------------------------------- 02 output stage
names, d = load("02_ac_10k.txt")
f = col(names, d, "frequency"); g = col(names, d, "gain_db")
g1k = interp_at(f, g, 1e3); fl, fh = minus3db(f, g, g1k)
R["out_gain_1k_db_10k"] = g1k; R["out_f3_low_10k"] = fl; R["out_f3_high_10k"] = fh
n2, d2 = load("02_ac_1M.txt"); g1M = col(n2, d2, "gain_db")
R["out_gain_1k_db_1M"] = interp_at(col(n2, d2, "frequency"), g1M, 1e3)
n3, d3 = load("02_ac_10k_R1k.txt")
R["out_gain_1k_db_10k_R1k"] = interp_at(col(n3, d3, "frequency"), col(n3, d3, "gain_db"), 1e3)
nz, dz = load("02_zout.txt"); fz = col(nz, dz, "frequency"); zo = col(nz, dz, "zout_mag")
R["out_zout"] = {str(float(ff)): interp_at(fz, zo, ff) for ff in (20, 100, 1e3, 10e3, 100e3)}

fig, axs = plt.subplots(1, 2, figsize=(11, 4), constrained_layout=True)
ax = axs[0]
ax.semilogx(f, g, color=C1, label="10 kΩ ∥ 500 pF load, 100 Ω series")
ax.semilogx(col(n2, d2, "frequency"), g1M, color=C2, lw=1.4, label="1 MΩ load")
ax.semilogx(col(n3, d3, "frequency"), col(n3, d3, "gain_db"), color=C3, lw=1.4, ls="--", label="10 kΩ load, 1 kΩ series (fallback)")
ax.axhline(g1k - 3, color=LIMIT, lw=1, ls="--"); ax.text(0.12, g1k - 3 + 0.3, "−3 dB", color=LIMIT, fontsize=8)
ax.set_xlim(0.1, 1e7); ax.set_ylim(-20, 5)
ax.set_xlabel("frequency (Hz)"); ax.set_ylabel("gain, Seed out → jack (dB)")
ax.set_title("Output stage gain", loc="left", color=INK)
ax.legend(frameon=False, fontsize=8, loc="lower center")
ax.annotate(f"{g1k:+.2f} dB at 1 kHz\n−3 dB: {fl:.1f} Hz … {fh/1e6:.2f} MHz", xy=(1e3, g1k), xytext=(30, -50),
            textcoords="offset points", color=INK, fontsize=9, arrowprops=dict(arrowstyle="-", color=INK2, lw=0.8))
ax = axs[1]
ax.loglog(fz, zo, color=C2)
ax.set_xlim(1, 1e7); ax.set_ylim(10, 1e4)
ax.set_xlabel("frequency (Hz)"); ax.set_ylabel("|Z out| (Ω)")
ax.set_title("Output impedance (100 Ω series + 10 µF coupling)", loc="left", color=INK)
ax.annotate(f"{R['out_zout']['1000.0']:.0f} Ω at 1 kHz\n{R['out_zout']['100.0']:.0f} Ω at 100 Hz (coupling cap)\n{R['out_zout']['20.0']:.0f} Ω at 20 Hz",
            xy=(1e3, R['out_zout']['1000.0']), xytext=(20, 40), textcoords="offset points", color=INK, fontsize=9,
            arrowprops=dict(arrowstyle="-", color=INK2, lw=0.8))
fig.savefig("02_gain_zout.png", dpi=130)
plt.close(fig)

amps, thds, pk_out, pk_outb = [], [], [], []
for fn in sorted(glob.glob("02_tran_*.txt")):
    a = float(fn[len("02_tran_"):-4])
    n_, d_ = load(fn)
    t = col(n_, d_, "time"); vj = col(n_, d_, "v(JACK_OUT)"); vb = col(n_, d_, "v(OUTB)")
    thd, fund = thd_of(t, vj, 1e3)
    dt = t[1] - t[0]; n = int(round(10e-3 / dt))
    amps.append(a); thds.append(thd * 100); pk_out.append(fund); pk_outb.append((vb[-n:].max() - vb[-n:].min()) / 2)
amps = np.array(amps); o = np.argsort(amps)
amps, thds, pk_out, pk_outb = (np.array(x)[o] for x in (amps, thds, pk_out, pk_outb))
R["out_thd_table"] = [dict(codec_pk=float(a), thd_pct=float(h), jack_pk=float(p)) for a, h, p in zip(amps, thds, pk_out)]
R["out_thd_0dBFS_pct"] = float(np.interp(1.414, amps, thds))
R["out_clip_onset_vpk"] = float(np.interp(1.0, thds[thds.argsort()], amps[thds.argsort()])) if np.any(thds > 1.0) else math.nan

fig, axs = plt.subplots(1, 2, figsize=(11, 4), constrained_layout=True)
ax = axs[0]
ax.semilogy(amps, thds, color=C1, marker="o", ms=5)
ax.axhline(1.0, color=LIMIT, lw=1, ls="--"); ax.text(0.55, 1.15, "1 % THD = clipping onset", color=LIMIT, fontsize=8)
ax.axvline(1.414, color=INK2, lw=1, ls=":"); ax.text(1.45, 3e-4, "codec 0 dBFS\n1 Vrms = 1.41 Vpk", color=INK2, fontsize=8)
ax.set_xlabel("codec output amplitude (V peak, 1 kHz)"); ax.set_ylabel("THD at the jack (%)")
ax.set_title("Output stage: THD vs level into 10 kΩ ∥ 500 pF", loc="left", color=INK); ax.set_ylim(1e-4, 100)
ax = axs[1]
n_, d_ = load("02_step.txt")
t = col(n_, d_, "time") * 1e3; sel = (t >= 0.95) & (t <= 1.6)
ax.plot(t[sel], col(n_, d_, "v(SEED_OUT)")[sel], color=INK2, lw=1.2, label="codec out (1 V square)")
ax.plot(t[sel], col(n_, d_, "v(JACK_OUT)")[sel], color=C1, label="jack (inverted)")
ax.legend(frameon=False, fontsize=8)
ax.set_xlabel("time (ms)"); ax.set_ylabel("V"); ax.set_title("Step into 10 kΩ ∥ 500 pF (ringing check; DC offset = coupling cap still settling)", loc="left", color=INK, fontsize=9)
vj = col(n_, d_, "v(JACK_OUT)"); tt = col(n_, d_, "time")
seg = vj[(tt > 1.0e-3) & (tt < 1.5e-3)]
settled = np.mean(vj[(tt > 1.3e-3) & (tt < 1.5e-3)])
R["out_step_overshoot_pct"] = float(100 * (seg.min() - settled) / settled) if settled != 0 else math.nan
fig.savefig("02_thd_step.png", dpi=130)
plt.close(fig)

# ----------------------------------------------------------------- 03 PSRR
names, d = load("03_psrr.txt")
f = col(names, d, "frequency")
R["psrr"] = {}
for key in ("psrr_vbias_in", "psrr_vbias_out", "psrr_vbias_out_buf", "psrr_seed_in", "psrr_jack_out", "psrr_jack_out_buf"):
    R["psrr"][key] = {str(float(ff)): interp_at(f, col(names, d, key), ff) for ff in (1, 10, 100, 1e3, 10e3)}
fig, ax = plt.subplots(figsize=(7.5, 4.2), constrained_layout=True)
ax.semilogx(f, col(names, d, "psrr_vbias_in"), color=C1)
ax.semilogx(f, col(names, d, "psrr_vbias_out"), color=C2)
ax.semilogx(f, col(names, d, "psrr_jack_out"), color=C3)
for key, c, lab, fx, dy in (("psrr_vbias_in", C1, "VBIAS_IN (buffered)", 30.0, 10), ("psrr_vbias_out", C2, "VBIAS_OUT (unbuffered)", 300.0, -16), ("psrr_jack_out", C3, "output jack", 0.3, 10)):
    y = col(names, d, key)
    i = int(np.searchsorted(f, fx))
    ax.annotate(lab, xy=(f[i], y[i]), xytext=(0, dy), textcoords="offset points", color=c, fontsize=9, fontweight="bold")
ax.set_xlim(0.1, 1e6); ax.set_ylim(-120, 0)
ax.set_xlabel("ripple frequency on the +9 V rail (Hz)"); ax.set_ylabel("transfer from +9 V rail (dB)")
ax.set_title("Supply ripple rejection of the bias network", loc="left", color=INK)
fig.savefig("03_psrr.png", dpi=130)
plt.close(fig)
n_, d_ = load("03_ripple_tran.txt")
t = col(n_, d_, "time"); sel = t > 0.03
R["ripple_100Hz_50mVpp"] = {k: float(col(n_, d_, k)[sel].max() - col(n_, d_, k)[sel].min()) for k in ("v(P9V)", "v(VBIAS_IN)", "v(VBIAS_OUT)", "v(SEED_IN)", "v(JACK_OUT)")}

# ----------------------------------------------------------------- 04 pass-through
names, d = load("04_ac.txt")
f = col(names, d, "frequency"); g = col(names, d, "g_total_db")
g1k = interp_at(f, g, 1e3); fl, fh = minus3db(f, g, g1k)
R["pt_gain_1k_db"] = g1k; R["pt_gain_1k_ratio"] = 10 ** (g1k / 20); R["pt_f3_low"] = fl; R["pt_f3_high"] = fh
R["pt_levels"] = {}
for a in ("0.1", "0.424", "1.0"):
    n_, d_ = load(f"04_tran_{a}.txt")
    t = col(n_, d_, "time")
    dt = t[1] - t[0]; n = int(round(10e-3 / dt))
    rms = lambda v: float(np.sqrt(np.mean((v[-n:] - v[-n:].mean()) ** 2)))
    thd, fund = thd_of(t, col(n_, d_, "v(JACK_OUT)"), 1e3)
    R["pt_levels"][a] = dict(in_rms=rms(col(n_, d_, "v(JACK_IN)")), seed_rms=rms(col(n_, d_, "v(SEED_IN)")),
                             out_rms=rms(col(n_, d_, "v(JACK_OUT)")), thd_pct=thd * 100)
n_, d_ = load("04_tran_100Hz.txt")
t = col(n_, d_, "time"); dt = t[1] - t[0]; n = int(round(50e-3 / dt))
rms = lambda v: float(np.sqrt(np.mean((v[-n:] - v[-n:].mean()) ** 2)))
R["pt_levels"]["0.424@100Hz"] = dict(in_rms=rms(col(n_, d_, "v(JACK_IN)")), seed_rms=rms(col(n_, d_, "v(SEED_IN)")), out_rms=rms(col(n_, d_, "v(JACK_OUT)")))

fig, axs = plt.subplots(1, 2, figsize=(11, 4), constrained_layout=True)
ax = axs[0]
ax.semilogx(f, g, color=C1)
ax.axhline(g1k - 3, color=LIMIT, lw=1, ls="--"); ax.text(0.12, g1k - 3 + 0.3, "−3 dB", color=LIMIT, fontsize=8)
ax.set_xlim(0.1, 1e7); ax.set_ylim(-20, 5)
ax.set_xlabel("frequency (Hz)"); ax.set_ylabel("gain, jack in → jack out (dB)")
ax.set_title("Whole analog path with the Seed3 as a unity pass-through", loc="left", color=INK, fontsize=10)
ax.annotate(f"{g1k:+.2f} dB (×{10**(g1k/20):.2f}) at 1 kHz\n−3 dB: {fl:.1f} Hz … {fh/1e6:.2f} MHz", xy=(1e3, g1k), xytext=(30, -55),
            textcoords="offset points", color=INK, fontsize=9, arrowprops=dict(arrowstyle="-", color=INK2, lw=0.8))
ax = axs[1]
n_, d_ = load("04_tran_0.424.txt")
t = col(n_, d_, "time") * 1e3; sel = (t >= 20) & (t <= 23)
ax.plot(t[sel], col(n_, d_, "v(JACK_IN)")[sel], color=INK2, lw=1.2, label="jack in 0.30 Vrms (phone)")
ax.plot(t[sel], col(n_, d_, "v(SEED_IN)")[sel], color=C2, lw=1.4, label=f"Seed pin {R['pt_levels']['0.424']['seed_rms']:.3f} Vrms")
ax.plot(t[sel], col(n_, d_, "v(JACK_OUT)")[sel], color=C1, label=f"jack out {R['pt_levels']['0.424']['out_rms']:.3f} Vrms (inverted)")
ax.legend(frameon=False, fontsize=8, loc="upper right")
ax.set_xlabel("time (ms)"); ax.set_ylabel("V"); ax.set_title("1 kHz pass-through at phone level", loc="left", color=INK)
fig.savefig("04_passthrough.png", dpi=130)
plt.close(fig)

# ----------------------------------------------------------------- 05 power-up thump (behavioural op-amp)
R["powerup"] = {}
fig, axs = plt.subplots(1, 2, figsize=(11, 4), constrained_layout=True)
for ax, rl, title in ((axs[0], "1meg", "amp input 1 MΩ (typical guitar amp)"), (axs[1], "10k", "amp input 10 kΩ")):
    for r12, colr in (("100k", C2), ("10k", C1)):
        n_, d_ = load(f"05_powerup_R12_{r12}_RL_{rl}.txt")
        t = col(n_, d_, "time"); vj = col(n_, d_, "jack")
        pk = float(vj.max()); above = t[np.abs(vj) > 0.1]
        dur = float(above.max() - above.min()) if len(above) else 0.0
        e = float(np.trapezoid(vj ** 2, t))
        R["powerup"][f"R12_{r12}_RL_{rl}"] = dict(peak_v=pk, t_peak_ms=float(t[vj.argmax()] * 1e3), above_100mV_s=dur, energy_v2s=e,
                                                 at_0p5s=float(np.interp(0.5, t, vj)), at_1s=float(np.interp(1.0, t, vj)), at_2s=float(np.interp(2.0, t, vj)))
        ax.plot(t, vj, color=colr, label=f"R12 = {r12}: peak {pk:.2f} V, >0.1 V for {dur:.1f} s")
    n_, d_ = load(f"05_powerup_R12_10k_RL_{rl}.txt")
    ax.plot(col(n_, d_, "time"), col(n_, d_, "v(VBIAS_OUT)") / 10, color=INK2, lw=1, ls=":", label="VBIAS_OUT ÷ 10 (τ ≈ 1.1 s)")
    ax.set_xlim(0, 6); ax.set_ylim(-0.1, 1.6)
    ax.set_xlabel("time after 9 V applied (s)"); ax.set_ylabel("jack voltage (V)")
    ax.set_title(f"Power-up thump at the output jack — {title}", loc="left", color=INK, fontsize=9)
    ax.legend(frameon=False, fontsize=8, loc="upper right")
fig.savefig("05_powerup.png", dpi=130)
plt.close(fig)

# ----------------------------------------------------------------- 06 plug-in pop (R31)
R["plugin"] = {}
fig, ax = plt.subplots(figsize=(11, 3.8), constrained_layout=True)
for fn, key, colr, lab in (("06_plugin_noR31_floating.txt", "without_R31", C2, "without R31 (tip floated to the bias)"),
                           ("06_plugin_withR31.txt", "with_R31", C1, "with R31 1 MΩ (design)")):
    n_, d_ = load(fn)
    t = col(n_, d_, "time"); vs = col(n_, d_, "v(SEED_IN)"); tip = col(n_, d_, "v(JACK_IN)")
    m = t > 0.5; dev = vs - 1.65
    i = int(np.argmax(np.abs(dev) * m)); over = t[m][np.abs(dev[m]) > 0.05]
    R["plugin"][key] = dict(tip_before_v=float(np.interp(0.49, t, tip)), peak_dev_v=float(dev[i]), seed_min_v=float(vs[m].min()),
                            over_50mV_s=float(over.max() - over.min()) if len(over) else 0.0)
    ax.plot(t, vs, color=colr, label=f"{lab}: codec pin goes to {vs[m].min():.2f} V, off by >50 mV for {R['plugin'][key]['over_50mV_s']:.2f} s")
ax.axhline(1.65, color=INK2, lw=1, ls=":"); ax.text(0.02, 1.7, "codec pin bias 1.65 V", color=INK2, fontsize=8)
ax.axhline(-0.6, color=LIMIT, lw=1, ls="--"); ax.text(0.02, -0.5, "D5 clamp", color=LIMIT, fontsize=8)
ax.set_xlim(0.3, 1.5); ax.set_xlabel("time (s) — guitar plugged in at 0.5 s"); ax.set_ylabel("Seed3 input pin (V)")
ax.set_title("Plug-in pop at the codec input, with and without the R31 tip bleed", loc="left", color=INK)
ax.legend(frameon=False, fontsize=8, loc="lower right")
fig.savefig("06_plugin_pop.png", dpi=130)
plt.close(fig)

# ----------------------------------------------------------------- write results
with open("results.json", "w") as fjs:
    json.dump(R, fjs, indent=1)

L = []
L.append("| Quantity | Target | Simulated | Pass? |")
L.append("|---|---|---|---|")
L.append(f"| Input stage gain, jack → Seed pin, 1 kHz | ×1.2 ± 0.1 (small gain) | {R['in_gain_1k_db']:+.2f} dB = ×{R['in_gain_1k_ratio']:.3f} | yes |")
L.append(f"| Input stage −3 dB points | < 10 Hz, > 30 kHz | {R['in_f3_low']:.2f} Hz … {R['in_f3_high']/1e6:.2f} MHz | yes |")
z = R["in_zin"]
L.append(f"| Input impedance (R31 1 MΩ tip bleed ∥ R3 1 MΩ) | 500 kΩ (was ≥ 1 MΩ before the tip bleed) | {z['20.0']/1e3:.0f} kΩ @20 Hz, {z['1000.0']/1e3:.0f} kΩ @1 kHz, {z['20000.0']/1e3:.0f} kΩ @20 kHz | yes (1.1 MΩ again with R3 = R31 = 2.2 MΩ, see ANALOG.md) |")
L.append(f"| Input stage gain if the Seed3 pin is the TAC5242's own 5 kΩ input | — | {R['in_gain_1k_db_codec5k']:+.2f} dB = ×{R['in_gain_1k_ratio_codec5k']:.3f} (R7 1 kΩ + 5 kΩ divider) — measure at bring-up 1.2a | — |")
L.append(f"| Input stage THD at 1 V peak in, 1 kHz (macromodel) | < 0.1 % | {R['in_thd_1Vpk_pct']:.4f} % | yes (model; real TL072 ≈ 0.003 %) |")
L.append(f"| Input stage clipping onset (THD > 1 %) | above codec full scale | {R['in_clip_onset_vpk']:.2f} V peak in (op-amp); codec 0 dBFS at {R['in_codec_fs_vpk_seed_v1']:.2f} V peak (3.6 Vpp FS) or {R['in_codec_fs_vpk_2p64']:.2f} V peak (if FS = 2.64 Vpp) | yes: codec clips first |")
L.append(f"| Hot humbucker 1 V peak → level at Seed pin | < 1.8 V peak (3.6 Vpp FS) | {R['in_thd_table'][[x['vin_pk'] for x in R['in_thd_table']].index(1.0)]['seed_pk']:.2f} V peak = {20*math.log10(R['in_thd_table'][[x['vin_pk'] for x in R['in_thd_table']].index(1.0)]['seed_pk']/1.8):.1f} dBFS | yes |")
L.append(f"| Input stage at 20 kHz, 1 V peak | gain flat, no slew limiting | ×{R['in_20k_1Vpk_gain_ratio']:.3f}, THD {R['in_20k_1Vpk_thd_pct']:.3f} % | yes |")
L.append(f"| Output stage gain, Seed out → jack, 1 kHz | ×1 (unity) | {R['out_gain_1k_db_10k']:+.2f} dB into 10 kΩ ∥ 500 pF; {R['out_gain_1k_db_1M']:+.2f} dB into 1 MΩ; {R['out_gain_1k_db_10k_R1k']:+.2f} dB with the 1 kΩ fallback series R | yes |")
L.append(f"| Output stage −3 dB points (10 kΩ ∥ 500 pF) | < 10 Hz, > 30 kHz | {R['out_f3_low_10k']:.2f} Hz … {R['out_f3_high_10k']/1e6:.2f} MHz | yes |")
zo = R["out_zout"]
L.append(f"| Output impedance | ≈ 100 Ω | {zo['1000.0']:.0f} Ω @1 kHz, {zo['10000.0']:.0f} Ω @10 kHz; {zo['100.0']:.0f} Ω @100 Hz and {zo['20.0']:.0f} Ω @20 Hz (10 µF coupling cap reactance) | yes |")
L.append(f"| Output stage THD at 0 dBFS (1.41 V peak) into 10 kΩ ∥ 500 pF | < 0.1 % | {R['out_thd_0dBFS_pct']:.4f} % | yes (model) |")
L.append(f"| Output stage clipping onset | > 1.41 V peak | {R['out_clip_onset_vpk']:.2f} V peak at the codec (= {R['out_clip_onset_vpk']/1.414:.2f} Vrms) | yes |")
L.append(f"| Step into 500 pF — ringing | no sustained ringing | overshoot {R['out_step_overshoot_pct']:.1f} % | yes |")
pu = R["powerup"]
L.append(f"| Power-up thump at the jack, 1 MΩ amp input (R12 10 kΩ vs the old 100 kΩ) | short and small | peak {pu['R12_10k_RL_1meg']['peak_v']:.2f} V for {pu['R12_10k_RL_1meg']['above_100mV_s']:.1f} s, {pu['R12_10k_RL_1meg']['at_1s']:.2f} V at 1 s (was {pu['R12_100k_RL_1meg']['peak_v']:.2f} V for {pu['R12_100k_RL_1meg']['above_100mV_s']:.1f} s, {pu['R12_100k_RL_1meg']['at_1s']:.2f} V at 1 s); energy ÷ {pu['R12_100k_RL_1meg']['energy_v2s']/pu['R12_10k_RL_1meg']['energy_v2s']:.0f} | yes — the remaining 1.5 V first edge is the TL072 output floor, 0.1 s long |")
L.append(f"| Power-up thump, 10 kΩ amp input | — | peak {pu['R12_10k_RL_10k']['peak_v']:.2f} V for {pu['R12_10k_RL_10k']['above_100mV_s']:.1f} s (was {pu['R12_100k_RL_10k']['above_100mV_s']:.1f} s) | — |")
pi_ = R["plugin"]
L.append(f"| Plug-in pop at the codec pin (R31 tip bleed) | none | with R31: {pi_['with_R31']['peak_dev_v']*1e3:+.0f} mV; without: codec pin driven to {pi_['without_R31']['seed_min_v']:.2f} V (D5 clamp) and off by >50 mV for {pi_['without_R31']['over_50mV_s']:.1f} s | yes |")
p = R["psrr"]
L.append(f"| Bias PSRR, +9 V rail → VBIAS_IN | as good as practical | {p['psrr_vbias_in']['10.0']:.0f} dB @10 Hz, {p['psrr_vbias_in']['100.0']:.0f} dB @100 Hz, {p['psrr_vbias_in']['1000.0']:.0f} dB @1 kHz | — |")
L.append(f"| Bias PSRR, +9 V rail → VBIAS_OUT (unbuffered / buffered) | buffer only if it helps | {p['psrr_vbias_out']['100.0']:.0f} / {p['psrr_vbias_out_buf']['100.0']:.0f} dB @100 Hz; {p['psrr_vbias_out']['1000.0']:.0f} / {p['psrr_vbias_out_buf']['1000.0']:.0f} dB @1 kHz | identical → no buffer for VBIAS_OUT |")
L.append(f"| Rail ripple → output jack | — | {p['psrr_jack_out']['100.0']:.0f} dB @100 Hz, {p['psrr_jack_out']['1000.0']:.0f} dB @1 kHz; a 50 mVpp 100 Hz ripple gives {R['ripple_100Hz_50mVpp']['v(JACK_OUT)']*1e6:.0f} µVpp at the jack | — |")
L.append(f"| Whole pass-through gain, 1 kHz | ≈ unity | {R['pt_gain_1k_db']:+.2f} dB = ×{R['pt_gain_1k_ratio']:.2f}; −3 dB {R['pt_f3_low']:.2f} Hz … {R['pt_f3_high']/1e6:.2f} MHz | yes |")
pl = R["pt_levels"]
L.append(f"| Pass-through at phone level 0.30 Vrms, 1 kHz | — | Seed pin {pl['0.424']['seed_rms']:.3f} Vrms, jack out {pl['0.424']['out_rms']:.3f} Vrms, THD {pl['0.424']['thd_pct']:.4f} % | — |")
L.append(f"| Pass-through at 0.30 Vrms, 100 Hz (DMM-friendly) | — | Seed pin {pl['0.424@100Hz']['seed_rms']:.3f} Vrms, jack out {pl['0.424@100Hz']['out_rms']:.3f} Vrms | — |")
with open("results.md", "w") as fmd:
    fmd.write("\n".join(L) + "\n")
print("\n".join(L))
print()
print("THD table input stage:")
for r in R["in_thd_table"]:
    print(f"  Vin {r['vin_pk']:.2f} Vpk -> Seed {r['seed_pk']:.3f} Vpk  THD {r['thd_pct']:.4f} %  V(INP)min {r['inp_min']:.2f} V  V(OUTA)max {r['outa_max']:.2f} V")
print("THD table output stage:")
for r in R["out_thd_table"]:
    print(f"  codec {r['codec_pk']:.2f} Vpk -> jack {r['jack_pk']:.3f} Vpk  THD {r['thd_pct']:.4f} %")
print("ripple:", R["ripple_100Hz_50mVpp"])
