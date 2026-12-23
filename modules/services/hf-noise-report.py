#!/usr/bin/env python3
"""Overnight report from hf-noise-log: when did the noise come on, on which bands.

  hf-noise-report [YYYY-MM-DD]   night starting that local date (default: last night)

Covers 15:00 local that day to 10:00 local the next day. Writes
<dir>/report-YYYY-MM-DD.png and .txt and prints the text:
  - per band (WSPR dial), hourly median floor (dBFS/Hz, relative) and spikiness
  - a time x frequency heatmap per band, to see the noise's shape
    (a broad hump, a comb of lines, one channel)
"""
import csv, datetime as dt, glob, os, sys
from collections import defaultdict
from zoneinfo import ZoneInfo
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

DIR = os.environ.get("HF_NOISE_DIR", os.path.expanduser("~/noise/log"))
TZ = ZoneInfo("America/Toronto")
BANDS = [(1.8e6, 2.0e6, "160m"), (3.5e6, 4.0e6, "80m"), (5.3e6, 5.5e6, "60m"), (7.0e6, 7.3e6, "40m"),
         (10.1e6, 10.15e6, "30m"), (14.0e6, 14.35e6, "20m"), (18.068e6, 18.168e6, "17m"),
         (21.0e6, 21.45e6, "15m"), (24.89e6, 24.99e6, "12m"), (28.0e6, 29.7e6, "10m")]


def band(hz):
    for lo, hi, n in BANDS:
        if lo <= hz <= hi:
            return n
    return f"{hz/1e6:.2f}MHz"


if len(sys.argv) > 1:
    day = dt.date.fromisoformat(sys.argv[1])
else:
    day = dt.datetime.now(TZ).date() - dt.timedelta(days=1)
t0 = dt.datetime.combine(day, dt.time(15), TZ)
t1 = t0 + dt.timedelta(hours=19)


def rows(prefix):
    for d in {t0.astimezone(dt.timezone.utc).date(), t1.astimezone(dt.timezone.utc).date()}:
        p = f"{DIR}/{prefix}-{d}.csv"
        if os.path.exists(p):
            for r in csv.DictReader(open(p)):
                t = dt.datetime.fromisoformat(r["utc"].replace("Z", "+00:00")).astimezone(TZ)
                if t0 <= t < t1:
                    yield t, r


samples = defaultdict(list)
for t, r in rows("samples"):
    samples[band(int(r["rig_hz"]))].append((t, float(r["floor_dbfs_hz"]), float(r["kurtosis"]), r["smeter_db"]))
cells = defaultdict(list)
for t, r in rows("cells"):
    cells[band(int(r["rig_hz"]))].append((t, int(r["cell_hz"]), float(r["floor_dbfs_hz"])))

if not samples:
    sys.exit(f"no samples between {t0} and {t1} in {DIR}")

lines = [f"HF noise, night of {day} (15:00 to 10:00 {TZ.key}), dBFS/Hz relative, higher = noisier",
         "Spikiness: ~1.9 = ordinary random noise, >2.3 = spiky/buzzy (man-made)", ""]
order = [n for _, _, n in BANDS if n in samples] + sorted(k for k in samples if k not in [b[2] for b in BANDS])
for n in order:
    lines.append(f"{n}:  hour  floor  spiky  S-meter  (n)")
    byh = defaultdict(list)
    for t, fl, k, s in samples[n]:
        byh[t.replace(minute=0, second=0, microsecond=0)].append((fl, k, s))
    base = np.percentile([fl for _, fl, _, _ in samples[n]], 10)
    for h in sorted(byh):
        v = byh[h]
        fl = np.median([a for a, _, _ in v])
        sm = [float(s) for _, _, s in v if s not in ("", None)]
        bar = "#" * int(max(0, round(fl - base)))
        lines.append(f"     {h:%a %H:00} {fl:6.1f} {np.median([b for _, b, _ in v]):5.2f} "
                     f"{(np.median(sm) if sm else float('nan')):+6.0f}   ({len(v):2d}) {bar}")
    lines.append("")
text = "\n".join(lines)

nb = len(order)
fig, axes = plt.subplots(nb + 1, 1, figsize=(13, 3 + 2.6 * nb), squeeze=False)
ax = axes[0][0]
for n in order:
    t, fl = zip(*[(a, b) for a, b, _, _ in samples[n]])
    ax.plot(t, fl, ".", ms=3, label=n)
ax.set_ylabel("floor dBFS/Hz")
ax.set_title(f"shop-sdr HF noise, night of {day} (each band relative to itself)")
ax.legend(fontsize=8, ncol=6)
ax.grid(alpha=.3)
for i, n in enumerate(order, start=1):
    ax = axes[i][0]
    c = cells.get(n, [])
    if not c:
        continue
    ts = sorted({a for a, _, _ in c})
    fs = sorted({b for _, b, _ in c})
    ti = {t: j for j, t in enumerate(ts)}
    fi = {f: j for j, f in enumerate(fs)}
    M = np.full((len(fs), len(ts)), np.nan)
    for a, b, v in c:
        M[fi[b], ti[a]] = v
    lo, hi = np.nanpercentile(M, 5), np.nanpercentile(M, 99)
    ax.pcolormesh(ts, np.array(fs) / 1e6, M, vmin=lo, vmax=hi, shading="nearest", cmap="magma")
    ax.set_ylabel(f"{n}\nMHz")
for a in axes[:, 0]:
    a.set_xlim(t0, t1)
fig.autofmt_xdate()
fig.tight_layout()
out = f"{DIR}/report-{day}"
fig.savefig(out + ".png", dpi=100)
open(out + ".txt", "w").write(text + "\n")
print(text)
print(f"wrote {out}.png and {out}.txt")
