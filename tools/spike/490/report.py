#!/usr/bin/env python3
"""Spike #490: pair send.log with the phone's probe.log and print latency,
suspend time and heartbeat gaps."""
import json, sys
sends = [json.loads(l) for l in open(sys.argv[1])]
probe = [json.loads(l) for l in open(sys.argv[2])]
ex = [p for p in probe if p["ev"] == "exists"]
for p in probe:
    if p["ev"] in ("start", "connected", "error", "postal", "self-gone"):
        print(p)
print("\nmail  sent      seen      latency(s)")
j = 0
for s in sends:
    while j < len(ex) and ex[j]["real"] < s["sent"] - 1:
        j += 1
    if j < len(ex):
        print(f"#{s['n']:<4} {s['sent']:.0f} {ex[j]['real']:.0f} {ex[j]['real'] - s['sent']:8.1f}")
        j += 1
    else:
        print(f"#{s['n']:<4} {s['sent']:.0f} MISSING")
hb = [p for p in probe if p["ev"] == "hb"]
gaps = sorted(((b["real"] - a["real"]), a["real"]) for a, b in zip(hb, hb[1:]))[-5:]
print("\nlargest heartbeat gaps (s, at):", [(round(g), int(t)) for g, t in gaps])
if probe:
    print("suspended total (s):", round((probe[-1]["boot"] - probe[-1]["mono"]) - (probe[0]["boot"] - probe[0]["mono"])))
