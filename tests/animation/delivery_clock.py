"""Evaluate callback cadence at actual delivery; preserve raw geometry reports."""
import copy
import json
import subprocess

VERSION = "after-commit-v1"


def timing_inputs(trace, suite):
    checks = [check for check in suite["checks"] if check["type"] == "callbackGaps"]
    if trace["scenario"].get("parameters", {}).get("sampleDeliveryClock") != VERSION or not checks:
        return None
    deliveries = [event for event in trace["events"] if event["name"] == "sample.delivery" and event["kind"] == "instant"]
    frames = trace["frames"]
    if len(deliveries) != len(frames):
        raise ValueError("Missing sample delivery records")
    timing = copy.deepcopy(trace)
    for frame, delivery in zip(timing["frames"], deliveries):
        if delivery.get("input", {}).get("index") != str(frame["index"]):
            raise ValueError("Sample delivery index mismatch")
        frame["time"] = delivery["time"]
        frame["observations"] = []
    cadence = [frame for frame in timing["frames"] if frame.get("label") is None]
    timing["gaps"] = [dict(start=a["time"], end=b["time"], reason="Recorded main-run-loop sampling interval")
                      for a, b in zip(cadence, cadence[1:])]
    timing["sampling"] = dict(phase="sample-delivery", frameSource="Actual delivery of each original probe sample",
                              geometrySource="none; retained in original trace", coordinateSpace="none", trackedElements=[])
    return timing, dict(id=suite["id"], checks=copy.deepcopy(checks))


def merge_results(original, callbacks, suite):
    expected = {check["id"] for check in suite["checks"]}
    replacements = {result["id"]: result for result in callbacks["results"]}
    if set(replacements) != expected or len(replacements) != len(callbacks["results"]):
        raise ValueError("Callback report does not match the unchanged suite")
    report = copy.deepcopy(original)
    report["results"] = [replacements.get(result["id"], result) for result in report["results"]]
    statuses = [result["status"] for result in report["results"] if result["required"]]
    code = 1 if "fail" in statuses else 2 if any(status != "pass" for status in statuses) else 0
    return report, code


def evaluate_delivery(cli, out, report, original_code, evidence):
    inputs = timing_inputs(json.loads((out / "trace.json").read_text()), json.loads((out / "suite.json").read_text()))
    if inputs is None:
        return report, original_code
    folder = out / "sample-delivery"
    folder.mkdir(exist_ok=True)
    timing, suite = inputs
    (folder / "trace.json").write_text(json.dumps(timing))
    (folder / "suite.json").write_text(json.dumps(suite))
    result = subprocess.run([str(cli), "evaluate", "--trace", str(folder / "trace.json"), "--suite", str(folder / "suite.json"),
                             "--report-dir", str(folder), *evidence], capture_output=True, text=True)
    if result.returncode not in (0, 1, 2):
        raise ValueError("Callback evaluation failed: " + result.stderr)
    combined, code = merge_results(report, json.loads((folder / "report.json").read_text()), suite)
    (out / "report.json").rename(out / "display-clock-report.json")
    (out / "report.txt").rename(out / "display-clock-report.txt")
    (out / "report.json").write_text(json.dumps(combined, indent=2))
    (out / "report.txt").write_text("\n".join(f'{r["status"]}: {r["id"]}: {r["summary"]}' for r in combined["results"]) + "\n")
    return combined, code
