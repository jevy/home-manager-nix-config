#!/usr/bin/env python3
"""HF noise logger for shop-sdr. Rides along with the WSPR beacon.

Every --interval seconds (at :30 in the minute, away from WSPR's even-minute
hops): read the IC-7300's dial and PTT over wfview's rigctld (:4532, read
only), skip if transmitting, open the RSPdx, capture ~1 s centred on the
7300's dial, close it again (so SparkSDR/sdrpp can still grab the RSPdx
when this unit is stopped).

Why centred on the 7300 dial: the RSPdx is fed from the PTRX-7300 on J1431,
after the 7300's band-pass filters, so it only hears what the current filter
passes. WSPR band hopping (80/40 at night, 40/20/10 by day) moves the window.

Levels are dBFS at a fixed RSPdx gain. Compare a frequency with itself over
time; across 7300 filters the gain differs (13 dB step at ~14.9 MHz).

Writes, per UTC day, in --dir:
  samples-YYYY-MM-DD.csv  utc,rig_hz,smeter_db,floor_dbfs_hz,kurtosis,peak
      floor   = median over the window of 25 kHz cell floors (signals ignored)
      kurtosis= E[p^2]/E[p]^2 of empty bins; ~1.9 random noise, higher = spiky
  cells-YYYY-MM-DD.csv    utc,rig_hz,cell_hz,floor_dbfs_hz   (25 kHz cells)
"""
import argparse, csv, datetime as dt, glob, json, os, socket, sys, time, urllib.request
from collections import defaultdict, deque
import numpy as np

ap = argparse.ArgumentParser()
ap.add_argument("--dir", default=os.path.expanduser("~/noise/log"))
ap.add_argument("--interval", type=int, default=60)
ap.add_argument("--rate", type=float, default=2e6)
ap.add_argument("--span", type=float, default=1.5e6, help="usable span around the dial")
ap.add_argument("--rfgr", type=float, default=4)
ap.add_argument("--ifgr", type=float, default=40)
ap.add_argument("--once", action="store_true")
ap.add_argument("--apprise", default=os.environ.get("HF_NOISE_APPRISE", ""),
                help="e.g. http://apprise.jevy.org/notify/home (empty = no alerts)")
ap.add_argument("--apprise-tag", default=os.environ.get("HF_NOISE_APPRISE_TAG", "ha"))
ap.add_argument("--mute-until", default=os.environ.get("HF_NOISE_MUTE_UNTIL", ""),
                help="local time, e.g. 2026-12-23T00:00: log alerts but don't send them before this")
ap.add_argument("--backtest", action="store_true", help="replay --dir CSVs through the detector, print alerts, exit")
args = ap.parse_args()
os.makedirs(args.dir, exist_ok=True)
N, CELL = 4096, 25e3


def rig(cmd):
    with socket.create_connection(("127.0.0.1", 4532), timeout=5) as s:
        s.sendall((cmd + "\n").encode())
        return s.recv(256).decode().split("\n")[0].strip()


def capture(center):
    import SoapySDR  # lazy: --backtest runs without the SDR stack
    from SoapySDR import SOAPY_SDR_RX, SOAPY_SDR_CF32
    d = SoapySDR.Device(dict(driver="sdrplay"))
    try:
        d.setAntenna(SOAPY_SDR_RX, 0, "Antenna C")
        d.setSampleRate(SOAPY_SDR_RX, 0, args.rate)
        d.setBandwidth(SOAPY_SDR_RX, 0, 1.536e6)
        d.setGainMode(SOAPY_SDR_RX, 0, False)
        d.setGain(SOAPY_SDR_RX, 0, "RFGR", args.rfgr)
        d.setGain(SOAPY_SDR_RX, 0, "IFGR", args.ifgr)
        for k in ("biasT_ctrl", "rfnotch_ctrl", "dabnotch_ctrl", "hdr_ctrl"):
            d.writeSetting(k, "false")
        d.setFrequency(SOAPY_SDR_RX, 0, float(center))
        st = d.setupStream(SOAPY_SDR_RX, SOAPY_SDR_CF32)
        d.activateStream(st)
        buf = np.zeros(N * 16, np.complex64)
        want = int(args.rate * 1.2)
        out, got, t0 = np.empty(want, np.complex64), 0, time.time()
        while got < want and time.time() - t0 < 10:
            r = d.readStream(st, [buf], min(len(buf), want - got), timeoutUs=1_000_000)
            if r.ret > 0:
                out[got:got + r.ret] = buf[:r.ret]
                got += r.ret
        d.deactivateStream(st)
        d.closeStream(st)
        return out[int(args.rate * 0.2):got]  # drop settling
    finally:
        del d


def analyse(x, center):
    frames = len(x) // N
    x = x[:frames * N].reshape(frames, N)
    win = np.blackman(N)
    P = np.abs(np.fft.fftshift(np.fft.fft(x * win, axis=1), axes=1)) ** 2
    P /= np.sum(win) ** 2 * (args.rate / N) * (np.sum(win ** 2) / np.sum(win) ** 2 * N)
    f = center + np.fft.fftshift(np.fft.fftfreq(N, 1 / args.rate))
    keep = (np.abs(f - center) <= args.span / 2) & (np.abs(f - center) > 8e3)
    med = np.median(P, axis=0)
    cells = {}
    for cid in np.unique(np.floor(f[keep] / CELL)):
        sel = keep & (np.floor(f / CELL) == cid)
        cells[int((cid + 0.5) * CELL)] = float(10 * np.log10(np.percentile(med[sel], 20)))
    quiet = keep & (med <= np.percentile(med[keep], 30))
    p = P[:, quiet]
    kurt = float(np.mean(np.mean(p ** 2, 0) / np.mean(p, 0) ** 2))
    return cells, float(np.median(list(cells.values()))), kurt, float(np.max(np.abs(x)))


def append(path, header, rows):
    new = not os.path.exists(path)
    with open(path, "a", newline="") as fh:
        w = csv.writer(fh)
        if new:
            w.writerow(header)
        w.writerows(rows)


class Detector:
    """Noise ON/OFF from the per-minute samples.

    Per WSPR dial (each 7300 filter has its own gain), the baseline is the
    median floor of recent calm samples (spikiness < 2.6). A sample is "hot"
    when floor >= baseline + RISE dB AND spikiness > SPIKY. Ignored on its
    own: the 12-minute bursts (spiky, floor unchanged), a lone odd sample,
    and dials with too little history.
      ON  after ON_N hot samples in a row
      OFF after OFF_N not-hot samples in a row
    Saturday 2026-12-19: floor +5 dB, spikiness 5-6, S-meter +17 dB.
    """
    RISE, SPIKY, ON_N, OFF_N, MIN_BASE = 3.0, 3.5, 3, 10, 60

    def __init__(self):
        self.calm = defaultdict(lambda: deque(maxlen=3 * 1440))
        self.on, self.hot, self.cold, self.since, self.worst = False, 0, 0, None, None

    def feed(self, utc, rig_hz, floor, kurt, smeter):
        """Returns None, or ("on"|"off", message)."""
        base_q = self.calm[rig_hz]
        base = float(np.median(base_q)) if len(base_q) >= self.MIN_BASE else None
        is_hot = base is not None and floor >= base + self.RISE and kurt > self.SPIKY
        if not is_hot and kurt < 2.6 and not self.on:
            base_q.append(floor)
        if is_hot:
            self.hot, self.cold = self.hot + 1, 0
            rise = floor - base
            if self.worst is None or rise > self.worst[0]:
                self.worst = (rise, rig_hz, smeter)
        else:
            self.hot, self.cold = 0, self.cold + 1
        band = f"{rig_hz/1e6:.3f} MHz"
        if not self.on and self.hot >= self.ON_N:
            self.on, self.since = True, utc
            return ("on", f"HF noise ON since {local(utc)}: {band} floor +{floor-base:.1f} dB, "
                          f"spiky {kurt:.1f}, S-meter {s_units(smeter)}. Grab the Yaesu (AM 4.1 MHz) and try the main breaker.")
        if self.on and self.cold >= self.OFF_N:
            self.on = False
            w = self.worst or (0, rig_hz, "")
            msg = (f"HF noise OFF at {local(utc)} (on since {local(self.since)}); "
                   f"worst +{w[0]:.1f} dB on {w[1]/1e6:.3f} MHz")
            self.worst = None
            return ("off", msg)
        return None


def s_units(db):
    """hamlib STRENGTH is dB relative to S9; 6 dB per S-unit below it."""
    try:
        v = float(db)
    except (TypeError, ValueError):
        return "?"
    return f"S9+{v:.0f}" if v >= 0 else f"S{max(0, 9 + v / 6):.0f}"


def local(utc):
    t = dt.datetime.fromisoformat(utc.replace("Z", "+00:00")).astimezone()
    return t.strftime("%a %H:%M")


def muted():
    return bool(args.mute_until) and dt.datetime.now() < dt.datetime.fromisoformat(args.mute_until)


def notify(kind, msg):
    """Returns True when sent (or when alerts are off), False when muted."""
    print(f"ALERT {kind}: {msg}", flush=True)
    if not args.apprise:
        return True
    if muted():
        print(f"(muted until {args.mute_until}, not sent)", flush=True)
        return False
    body = json.dumps({"title": f"HF noise {kind.upper()}", "body": msg, "tag": args.apprise_tag}).encode()
    req = urllib.request.Request(args.apprise, data=body, headers={"Content-Type": "application/json"})
    try:
        urllib.request.urlopen(req, timeout=15).read()
    except Exception as e:
        print(f"apprise failed: {e}", file=sys.stderr, flush=True)
    return True


det = Detector()
# Prime baselines from the last 3 days of logs, so a restart doesn't go blind.
for p in sorted(glob.glob(f"{args.dir}/samples-*.csv"))[-4:]:
    for r in csv.DictReader(open(p)):
        ev = det.feed(r["utc"], int(r["rig_hz"]), float(r["floor_dbfs_hz"]), float(r["kurtosis"]), r["smeter_db"])
        if args.backtest and ev:
            print(f"ALERT {ev[0]}: {ev[1]}")
if args.backtest:
    sys.exit(0)
det.on, det.hot, det.cold, det.worst = False, 0, 0, None  # don't inherit an alert state from old logs
held_on = None

while True:
    now = time.time()
    if not args.once:  # sleep to :30 of the next slot
        nxt = (now // args.interval + 1) * args.interval + 30
        time.sleep(max(0, nxt - now))
    try:
        if rig("t") == "1":
            raise RuntimeError("transmitting")
        rig_hz = int(float(rig("f")))
        smeter = rig("l STRENGTH")
        x = capture(rig_hz)
        if rig("t") == "1" or int(float(rig("f"))) != rig_hz:
            raise RuntimeError("rig keyed or retuned during capture")
        cells, floor, kurt, peak = analyse(x, rig_hz)
        ts = dt.datetime.now(dt.timezone.utc)
        day, utc = ts.strftime("%Y-%m-%d"), ts.strftime("%Y-%m-%dT%H:%M:%SZ")
        append(f"{args.dir}/samples-{day}.csv",
               ["utc", "rig_hz", "smeter_db", "floor_dbfs_hz", "kurtosis", "peak"],
               [[utc, rig_hz, smeter, round(floor, 2), round(kurt, 3), round(peak, 3)]])
        append(f"{args.dir}/cells-{day}.csv", ["utc", "rig_hz", "cell_hz", "floor_dbfs_hz"],
               [[utc, rig_hz, c, round(v, 2)] for c, v in sorted(cells.items())])
        print(f"{utc} {rig_hz/1e6:.4f} MHz floor {floor:.1f} dBFS/Hz kurt {kurt:.2f} S {smeter}", flush=True)
        ev = det.feed(utc, rig_hz, floor, kurt, smeter)
        if ev:
            sent = notify(*ev)
            # An ON held back by the mute is sent once the mute ends, if the
            # noise is still on (2026-12-22: ON at 23:34 during the mute,
            # still on at 08:00, phone never told). An OFF clears it.
            held_on = None if ev[0] == "off" or sent else ev[1]
        elif det.on and held_on and not muted():
            notify("on", "STILL ON (started while alerts were muted). " + held_on)
            held_on = None
    except Exception as e:  # radio off, RSPdx busy, wfview restarting: skip this slot
        print(f"skip: {e}", file=sys.stderr, flush=True)
    if args.once:
        break
