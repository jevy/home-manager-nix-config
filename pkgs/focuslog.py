import datetime
import json
import os
import re
import select
import socket
import statistics
import subprocess
import sys
import time
from collections import Counter, defaultdict

DIR = os.environ.get("FOCUSLOG_DIR", os.path.expanduser("~/.local/share/focuslog"))
HERDR_SOCK = os.path.expanduser("~/.config/herdr/herdr.sock")
HEARTBEAT = os.path.join(DIR, ".heartbeat")
LAST_WIN = os.path.join(DIR, ".last-window")
TERMINALS = {"Ghostty"}
WATCHED = ["Slack"]
AFK_AFTER = 120
TICK = 5
GAP = 60
PASS_THROUGH = 3.0
STRETCH = 300
FINISHED = {"idle", "done", "blocked"}


def log(src, ts=None, **fields):
    os.makedirs(DIR, mode=0o700, exist_ok=True)
    now = time.time()
    path = os.path.join(DIR, time.strftime("%Y-%m-%d", time.localtime(now)) + ".jsonl")
    line = json.dumps({"ts": round(ts or now, 3), "src": src, **fields}, ensure_ascii=False)
    fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    try:
        os.write(fd, (line + "\n").encode())
    finally:
        os.close(fd)


def run_json(argv):
    try:
        out = subprocess.run(argv, capture_output=True, text=True, timeout=3).stdout
        return json.loads(out)
    except Exception:
        return {}


def cmd_yabai(event):
    w = run_json(["yabai", "-m", "query", "--windows", "--window"])
    if event == "window_title_changed":
        if str(w.get("id")) != os.environ.get("YABAI_WINDOW_ID") or w.get("app") in TERMINALS:
            return
    seen = f"{w.get('app')}\t{w.get('title')}"
    try:
        with open(LAST_WIN) as f:
            repeat = f.read() == seen
    except OSError:
        repeat = False
    if repeat and event == "window_title_changed":
        return
    log("win", event=event, app=w.get("app"), title=w.get("title"), space=w.get("space"))
    if not repeat:
        fd = os.open(LAST_WIN, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(seen)


def idle_seconds():
    try:
        out = subprocess.run(
            ["/usr/sbin/ioreg", "-c", "IOHIDSystem"], capture_output=True, text=True, timeout=3
        ).stdout
        m = re.search(r'"HIDIdleTime" = (\d+)', out)
        return int(m.group(1)) / 1e9 if m else 0.0
    except Exception:
        return 0.0


def herdr_connect():
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(3)
    s.connect(HERDR_SOCK)
    subs = [{"type": t} for t in ("pane.focused", "tab.focused", "workspace.focused")]
    req = {"id": "focuslog", "method": "events.subscribe", "params": {"subscriptions": subs}}
    s.sendall((json.dumps(req) + "\n").encode())
    return s


def herdr_panes():
    return run_json(["herdr", "pane", "list"]).get("result", {}).get("panes", [])


def herdr_focused(panes):
    spaces = run_json(["herdr", "workspace", "list"]).get("result", {}).get("workspaces", [])
    pane = next((p for p in panes if p.get("focused")), None)
    if not pane:
        return None
    ws = next((w for w in spaces if w.get("workspace_id") == pane.get("workspace_id")), {})
    return {
        "pane": pane.get("pane_id"),
        "ws": pane.get("workspace_id"),
        "ws_label": ws.get("label"),
        "ws_number": ws.get("number"),
        "agent": pane.get("agent"),
        "status": pane.get("agent_status"),
        "cwd": pane.get("foreground_cwd") or pane.get("cwd"),
        "title": pane.get("terminal_title_stripped"),
    }


def cmd_daemon():
    os.makedirs(DIR, mode=0o700, exist_ok=True)
    try:
        log("afk", ts=os.path.getmtime(HEARTBEAT), state="afk", why="daemon-restart")
    except OSError:
        pass
    log("daemon", state="start")

    conn = None
    buf = b""
    afk = True
    last_tick = time.time()
    last_pane = None
    status = {}

    def note_focus():
        nonlocal last_pane
        f = herdr_focused(herdr_panes())
        if f and f["pane"] != last_pane:
            last_pane = f["pane"]
            log("pane", **f)

    while True:
        if conn is None:
            try:
                conn = herdr_connect()
                buf = b""
                last_pane = None
                note_focus()
            except OSError:
                conn = None

        ready = select.select([conn], [], [], TICK)[0] if conn else (time.sleep(TICK) or [])
        if ready:
            try:
                chunk = conn.recv(65536)
            except OSError:
                chunk = b""
            if not chunk:
                conn.close()
                conn = None
            buf += chunk
            *lines, buf = buf.split(b"\n")
            focus_changed = False
            for raw in lines:
                try:
                    ev = json.loads(raw)
                except ValueError:
                    continue
                kind = ev.get("event")
                if kind in ("pane_focused", "tab_focused", "workspace_focused"):
                    focus_changed = True
            if focus_changed:
                note_focus()

        now = time.time()
        if now - last_tick > GAP:
            log("afk", ts=last_tick, state="afk", why="gap", until=round(now, 3))
            afk = True
        if conn and now - last_tick >= 1:
            for p in herdr_panes():
                pid, st = p.get("pane_id"), p.get("agent_status")
                if pid in status and status[pid] != st:
                    log("agent", pane=pid, ws=p.get("workspace_id"), status=st, agent=p.get("agent"))
                status[pid] = st
        last_tick = now
        idle = idle_seconds()
        if not afk and idle >= AFK_AFTER:
            afk = True
            log("afk", ts=now - idle, state="afk", why="idle")
        elif afk and idle < AFK_AFTER:
            afk = False
            log("afk", state="active")
        with open(HEARTBEAT, "w"):
            pass


def fmt(seconds):
    if seconds < 60:
        return f"{seconds:.0f}s"
    m = int(round(seconds / 60))
    return f"{m // 60}h{m % 60:02d}m" if m >= 60 else f"{m}m"


def clock(ts):
    return time.strftime("%H:%M", time.localtime(ts))


def load(day):
    path = os.path.join(DIR, day.isoformat() + ".jsonl")
    events = []
    resumed = 0
    try:
        with open(path) as f:
            for line in f:
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                if e["src"] == "afk":
                    if e["state"] == "afk" and e["ts"] <= resumed:
                        e["ts"] = resumed + 0.001
                    elif e["state"] == "active":
                        resumed = e["ts"]
                events.append(e)
    except FileNotFoundError:
        pass
    return sorted(events, key=lambda e: e["ts"])


def segments(events, end):
    win = pane = None
    afk = False
    left_at = {}
    finished_at = {}
    segs = []
    cur = None

    def context():
        if afk or not win or not win.get("app"):
            return None
        if win["app"] in TERMINALS and pane:
            name = f"herdr #{pane.get('ws_number')} {pane.get('ws_label') or pane['ws']}"
            return (name, pane["pane"], pane.get("title"))
        return (win["app"], None, win.get("title"))

    def close(ts):
        nonlocal cur
        if cur and ts > cur["start"]:
            cur["end"] = ts
            segs.append(cur)
            if cur["pane"]:
                left_at[cur["pane"]] = ts
        cur = None

    for e in events + [{"ts": end, "src": "end"}]:
        ts = e["ts"]
        before = context()
        if e["src"] == "win":
            win = e
        elif e["src"] == "pane":
            pane = e
        elif e["src"] == "afk":
            afk = e["state"] == "afk"
        elif e["src"] == "agent":
            if e["status"] in FINISHED:
                finished_at[e["pane"]] = ts
            continue
        after = context()
        if e["src"] != "end" and after == before and cur:
            continue
        close(ts)
        if after and e["src"] != "end":
            task, p, title = after
            reactive = None
            if p:
                reactive = finished_at.get(p, 0) > left_at.get(p, 0)
            cur = {"start": ts, "task": task, "pane": p, "title": title, "reactive": reactive}
    return segs


def merge(segs, key):
    out = []
    for s in segs:
        if out and key(out[-1]) == key(s) and s["start"] - out[-1]["end"] < 1:
            out[-1]["end"] = s["end"]
        else:
            out.append(dict(s))
    return out


def collapse(segs, key):
    out = []
    prev_end = None
    for s in segs:
        contiguous = out and s["start"] - prev_end < 1
        prev_end = s["end"]
        if s["end"] - s["start"] < PASS_THROUGH:
            if contiguous:
                out[-1]["end"] = s["end"]
        elif contiguous and key(out[-1]) == key(s):
            out[-1]["end"] = s["end"]
        else:
            out.append(dict(s))
    return out


def cmd_report(arg):
    day = datetime.date.fromisoformat(arg) if arg else datetime.date.today()
    events = load(day)
    if not events:
        print(f"focuslog: no events for {day} in {DIR}")
        return
    end = time.time() if day == datetime.date.today() else events[-1]["ts"]
    titled = merge(segments(events, end), lambda s: (s["task"], s["pane"], s["title"]))
    fine = collapse(merge(titled, lambda s: (s["task"], s["pane"])), lambda s: (s["task"], s["pane"]))
    tasks = merge(fine, lambda s: s["task"])
    if not tasks:
        print(f"focuslog: nothing but idle time on {day}")
        return

    def dur(s):
        return s["end"] - s["start"]

    active = sum(map(dur, tasks))
    switches = len(tasks) - 1
    longest = max(tasks, key=dur)
    eleven = datetime.datetime.combine(day, datetime.time(11)).timestamp()
    morning = [dict(s, end=min(s["end"], eleven)) for s in tasks if s["start"] < eleven]

    print(f"focuslog {day:%Y-%m-%d %a}   active {fmt(active)}   {clock(tasks[0]['start'])}-{clock(tasks[-1]['end'])}")
    asleep = 0.0
    for i, e in enumerate(events):
        if e["src"] == "afk" and e.get("why") in ("gap", "daemon-restart"):
            until = e.get("until") or (events[i + 1]["ts"] if i + 1 < len(events) else end)
            asleep += max(0.0, min(until, tasks[-1]["end"]) - max(e["ts"], tasks[0]["start"]))
    awake = tasks[-1]["end"] - tasks[0]["start"] - asleep
    print(f"awake               {fmt(awake)}  ({fmt(active)} active, {fmt(awake - active)} idle or on a call, {fmt(asleep)} asleep)")
    print(f"switches            {switches}  ({switches / (active / 3600):.0f}/h of active time)")
    print(f"median dwell        {statistics.median(map(dur, tasks)):.0f}s")
    stretches = [s for s in tasks if dur(s) >= STRETCH]
    in_stretch = sum(map(dur, stretches))
    print(
        f"in {fmt(STRETCH)}+ stretches    {fmt(in_stretch)}  ({in_stretch / active * 100:.0f}% of active time, "
        f"{len(stretches)} stretches)"
    )
    print(f"longest stretch     {fmt(dur(longest))}  {clock(longest['start'])}-{clock(longest['end'])}  {longest['task']}")
    if morning:
        m = max(morning, key=dur)
        print(f"longest before 11   {fmt(dur(m))}  {clock(m['start'])}-{clock(m['end'])}  {m['task']}")
    for app in WATCHED:
        visits = [s for s in tasks if s["task"] == app]
        if visits:
            print(
                f"{app:<19} {len(visits)} visits, {fmt(sum(map(dur, visits)))} total, "
                f"median visit {statistics.median(map(dur, visits)):.0f}s"
            )
    entries = [s for s in fine if s["pane"]]
    reactive = sum(1 for s in entries if s["reactive"])
    if entries:
        print(
            f"pane entries        {len(entries)}: {reactive} reactive (agent finished or blocked "
            f"since you left), {len(entries) - reactive} self-initiated"
        )

    print("\ntime by context")
    totals = Counter()
    for s in tasks:
        totals[s["task"]] += dur(s)
    for task, t in totals.most_common(15):
        print(f"  {fmt(t):>6}  {task}")

    print("\ntime by title")
    by_title = Counter()
    for s in titled:
        by_title[(s["task"], s["title"] or "")] += s["end"] - s["start"]
    for (task, title), t in by_title.most_common(20):
        print(f"  {fmt(t):>6}  {task}: {title[:70]}")

    print("\nby hour     active  switches  " + "  ".join(a.lower() for a in WATCHED))
    hours = defaultdict(lambda: {"active": 0.0, "switches": 0, **{a: 0 for a in WATCHED}})
    for i, s in enumerate(tasks):
        h = time.localtime(s["start"]).tm_hour
        if i:
            hours[h]["switches"] += 1
        if s["task"] in WATCHED:
            hours[h][s["task"]] += 1
        t = s["start"]
        while t < s["end"]:
            nxt = min(s["end"], (int(t) // 3600 + 1) * 3600)
            hours[time.localtime(t).tm_hour]["active"] += nxt - t
            t = nxt
    for h in sorted(hours):
        row = hours[h]
        bar = "#" * min(40, row["switches"])
        watched = "  ".join(f"{row[a]:>{len(a)}}" for a in WATCHED)
        print(f"  {h:02d}:00   {fmt(row['active']):>6}  {row['switches']:>8}  {watched}  {bar}")


def main():
    args = sys.argv[1:]
    if args[:1] == ["yabai"] and len(args) == 2:
        cmd_yabai(args[1])
    elif args == ["daemon"]:
        cmd_daemon()
    elif args[:1] == ["report"] and len(args) <= 2:
        cmd_report(args[1] if len(args) == 2 else None)
    else:
        print("usage: focuslog report [YYYY-MM-DD] | daemon | yabai <event>", file=sys.stderr)
        sys.exit(2)


main()
