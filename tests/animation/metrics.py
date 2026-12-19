#!/usr/bin/env python3
"""Summarize threshold-relevant metrics from open-conversation traces.

Usage: python3 tests/animation/metrics.py <runs-dir> [<runs-dir>...]

Prints, per directory, the distribution of the title offset from the divider during
the open, the fastest vertical message motion, the longest display-link interval in
the open, the open duration, sizing repeats and post-open title motion. Thresholds in
AnimationThresholds.swift come from comparing these across normal and defect runs.
"""
import collections
import json
from pathlib import Path
import statistics
import sys

from measurement import selection_latency_ms


def interval(events, name):
    begin = next((e["time"] for e in events if e["name"] == name and e["kind"] == "begin"), None)
    end = next((e["time"] for e in events if e["name"] == name and e["kind"] == "end"), None)
    return begin, end


def metrics(trace):
    frames = [f for f in trace["frames"] if f.get("label") is None]
    begin, end = interval(trace["events"], "transition.open")
    if begin is None or end is None:
        return None
    window = [f for f in frames if begin <= f["time"] <= end]
    offsets = []
    for frame in window:
        found = {o["id"]: o for o in frame["observations"] if o["status"] == "observed"}
        if "title.detail" in found and "divider" in found:
            title, divider = found["title.detail"]["frame"], found["divider"]["frame"]
            offsets.append(title["x"] - (divider["x"] + divider["width"] / 2))
    speeds = []
    tracks = collections.defaultdict(list)
    for frame in frames:
        if begin <= frame["time"] <= end + 0.3:
            for o in frame["observations"]:
                if o["id"].startswith("message.") and o["status"] == "observed":
                    tracks[o["id"]].append((frame["time"], o["frame"]["y"]))
    for samples in tracks.values():
        for (t0, y0), (t1, y1) in zip(samples, samples[1:]):
            speeds.append(abs(y1 - y0) - 1)
    gaps = [b["time"] - a["time"] for a, b in zip(window, window[1:])]
    sizes = [e for e in trace["events"] if e["name"] == "message.size"]
    keys = collections.Counter(tuple(sorted(e["input"].items())) for e in sizes)
    after = [f for f in frames if f["time"] >= end + 0.05]
    titles = [o["frame"]["x"] for f in after for o in f["observations"] if o["id"] == "title.detail" and o["status"] == "observed"]
    return {
        "titleOffsetMin": min(offsets) if offsets else None,
        "titleOffsetMax": max(offsets) if offsets else None,
        "titleDeviation": max(abs(o - 20) for o in offsets) if offsets else None,
        "messageVerticalStepMax": max(speeds) if speeds else 0,
        "longestCallbackInOpen": max(gaps) if gaps else None,
        "openDuration": end - begin,
        "sizingEvents": len(sizes),
        "sizingRepeats": sum(count - 1 for count in keys.values()),
        "titleMotionAfterOpen": (max(titles) - min(titles)) if titles else None,
    }


def describe(values):
    values = [v for v in values if v is not None]
    if not values:
        return "n/a"
    return f"min {min(values):.3f}  median {statistics.median(values):.3f}  max {max(values):.3f}  (n={len(values)})"


for directory in sys.argv[1:]:
    rows = []
    for path in sorted(Path(directory).glob("run-*/trace.json")):
        result = metrics(json.loads(path.read_text()))
        if result:
            cadence = path.parent / "cadence" / "trace.json"
            result["selectionToCallbackMs"] = selection_latency_ms(json.loads(cadence.read_text())) if cadence.exists() else None
            rows.append(result)
    print(f"{directory}: {len(rows)} traces")
    for key in rows[0] if rows else []:
        print(f"  {key:24s} {describe([row[key] for row in rows])}")
