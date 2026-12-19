#!/usr/bin/env python3
"""Compare Animation Testing traces of two builds, for refactoring.

Usage: python3 tests/animation/characterize.py <baseline-dir> <candidate-dir>

Each directory holds one sub-directory per scenario, as written by
`run.py --output <dir>/<scenario>`. A scenario is compared when both sides have it.
The baseline's runs give the accepted range of every value; each candidate run must
fall inside it, within a tolerance. Values that vary between baseline runs, such as how
far an interrupted transition gets, are given that much more room. Compared per scenario:

- how often each instrumented event ran (exact)
- the app states the scenario passed through, and the final state (exact)
- the frame of every tracked element just before each step and at the end (0.5 pt)
- the extremes of every element's x, y, width and height over the run (4 pt), and of
  the detail title's distance from the divider, setting aside one sample at each extreme
- the duration of every transition interval (60 ms)

Exit status is 0 when nothing differs, 1 otherwise.
"""
import collections
import json
from pathlib import Path
import sys

SETTLED_TOLERANCE = 0.5
ENVELOPE_TOLERANCE = 4.0
DURATION_TOLERANCE = 0.06
AXES = ("x", "y", "width", "height")


def observed(frame):
    return {o["id"]: o["frame"] for o in frame["observations"] if o["status"] == "observed" and not o["isHidden"]}


def fingerprint(trace):
    frames = [f for f in trace["frames"] if f.get("label") is None]
    events = trace["events"]
    numbers = {}
    exact = {}

    for name, count in collections.Counter(e["name"] for e in events if e["kind"] != "state").items():
        exact[f"count {name}"] = count
    states = [tuple(sorted(e["input"].items())) for e in events if e["kind"] == "state"]
    path = [s for index, s in enumerate(states) if index == 0 or s != states[index - 1]]
    exact["states"] = tuple(path)
    exact["final state"] = path[-1] if path else None

    # Settled geometry just before each later step and at the end of the trace. A step that
    # interrupts the previous one within a second has no settled state before it.
    steps = [e["time"] for e in events if e["name"] == "scenario.step"]
    checkpoints = [(f"before step {index}", time - 0.05) for index, time in enumerate(steps)
                   if index > 0 and time - steps[index - 1] >= 1]
    checkpoints.append(("end", frames[-1]["time"]))
    for label, time in checkpoints:
        frame = max((f for f in frames if f["time"] <= time), key=lambda f: f["time"], default=None)
        found = observed(frame) if frame else {}
        exact[f"elements {label}"] = tuple(sorted(found))
        for element, rect in found.items():
            for axis in AXES:
                numbers[f"settled {label} {element}.{axis}"] = (rect[axis], SETTLED_TOLERANCE)

    samples = collections.defaultdict(list)
    for frame in frames:
        found = observed(frame)
        values = {f"{element}.{axis}": rect[axis] for element, rect in found.items() for axis in AXES}
        if "title.detail" in found and "divider" in found:
            divider = found["divider"]
            values["title.detail - divider"] = found["title.detail"]["x"] - (divider["x"] + divider["width"] / 2)
        for key, value in values.items():
            samples[key].append(value)
    for key, values in samples.items():
        # The sample taken in the turn that starts a transition can mix old and new positions,
        # so one sample at each extreme is set aside. The suites judge single-frame jumps.
        values = sorted(values)[1:-1] or values
        # An element that starts or ends at speed is caught up to one sample's travel from its extreme.
        numbers[f"lowest {key}"] = (values[0], ENVELOPE_TOLERANCE + values[min(1, len(values) - 1)] - values[0])
        numbers[f"highest {key}"] = (values[-1], ENVELOPE_TOLERANCE + values[-1] - values[max(-2, -len(values))])

    begins = collections.defaultdict(list)
    occurrence = collections.Counter()
    for event in events:
        if event["kind"] == "begin":
            begins[event["name"]].append(event["time"])
        elif event["kind"] == "end" and begins[event["name"]]:
            index = occurrence[event["name"]]
            occurrence[event["name"]] += 1
            # Overlapping intervals end in the order they began.
            numbers[f"duration {event['name']}[{index}]"] = (event["time"] - begins[event["name"]].pop(0), DURATION_TOLERANCE)
    return exact, numbers


def load(directory):
    return [(path.parent.name, fingerprint(json.loads(path.read_text())))
            for path in sorted(directory.glob("run-*/trace.json"))]


def compare(scenario, baseline, candidate):
    differences = []
    exact_keys = set().union(*(exact for _, (exact, _) in baseline))
    number_keys = set().union(*(numbers for _, (_, numbers) in baseline))
    for run, (exact, numbers) in candidate:
        for key in sorted(exact_keys | set(exact)):
            accepted = {base.get(key) for _, (base, _) in baseline}
            if exact.get(key) not in accepted:
                differences.append(f"{scenario} {run}: {key} is {describe(exact.get(key))}, baseline {describe(accepted)}")
        for key in sorted(number_keys | set(numbers)):
            values = [base[key][0] for _, (_, base) in baseline if key in base]
            if key not in numbers or not values:
                # An element seen in only some baseline runs may be missing.
                if len(values) in (0, len(baseline)):
                    side = "candidate" if key not in numbers else "baseline"
                    differences.append(f"{scenario} {run}: {key} is missing from the {side}")
                continue
            value, tolerance = numbers[key]
            tolerance = max([tolerance] + [base[key][1] for _, (_, base) in baseline if key in base])
            if not key.startswith("settled"):
                # How far an interrupted transition gets depends on timing. Values that vary
                # between baseline runs get that much more room.
                tolerance += max(values) - min(values)
            if not min(values) - tolerance <= value <= max(values) + tolerance:
                differences.append(
                    f"{scenario} {run}: {key} is {value:.2f}, baseline {min(values):.2f} to {max(values):.2f}")
    return differences


def describe(value):
    text = str(value)
    return text if len(text) <= 300 else text[:300] + "…"


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    baseline_root, candidate_root = Path(sys.argv[1]), Path(sys.argv[2])
    differences = []
    compared = 0
    for directory in sorted(p for p in baseline_root.iterdir() if p.is_dir()):
        baseline, candidate = load(directory), load(candidate_root / directory.name)
        if not baseline or not candidate:
            print(f"{directory.name}: skipped ({len(baseline)} baseline runs, {len(candidate)} candidate runs)")
            continue
        compared += 1
        found = compare(directory.name, baseline, candidate)
        print(f"{directory.name}: {len(baseline)} baseline runs, {len(candidate)} candidate runs, "
              f"{len(found)} differences")
        differences += found
    for line in differences[:200]:
        print("  " + line)
    if len(differences) > 200:
        print(f"  … {len(differences) - 200} more")
    if not compared:
        sys.exit("No scenario had runs on both sides.")
    sys.exit(1 if differences else 0)


if __name__ == "__main__":
    main()
