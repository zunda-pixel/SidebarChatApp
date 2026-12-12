"""Align recordings whose bottom-leading sync markers span a window rotation."""
import copy
import json
from pathlib import Path
import statistics
import subprocess
import tempfile


def marker_window(marker, window):
    # AnimationTesting 0.1.0 places each marker at (0, window.height - size).
    frame = marker["frame"]
    height = frame["y"] + frame["height"]
    if frame["x"] != 0 or frame["width"] <= 0 or frame["height"] <= 0:
        raise ValueError("Expected AnimationTesting's bottom-leading sync marker")
    for size in (window, {"width": window["height"], "height": window["width"]}):
        if abs(size["height"] - height) < 0.5:
            return size
    raise ValueError("Sync marker does not match either window orientation")


def merge_alignments(records):
    if not records or any(r["matchedEdges"] != 2 for r in records):
        raise ValueError("Each sync marker must match its appearance and disappearance")
    first = records[0]
    if any(r["videoFrameCount"] != first["videoFrameCount"] or r["videoPath"] != first["videoPath"]
           for r in records):
        raise ValueError("Sync markers must come from the same recording")
    offset = statistics.median(r["offset"] for r in records)
    return {
        **first,
        "offset": offset,
        "errorBound": max(abs(r["offset"] - offset) + r["errorBound"] for r in records),
        "matchedEdges": sum(r["matchedEdges"] for r in records),
    }


def sync_recording(cli, trace_path, video):
    """Use the published CLI, projecting each rotated marker into its own window.

    Only videoSync and the video artifact change in the original trace. The temporary
    projections are never used to evaluate app state or geometry.
    """
    trace_path, video = Path(trace_path), Path(video)
    trace = json.loads(trace_path.read_text())
    markers = trace.get("syncMarkers", [])
    command = [str(cli), "sync", "--trace", str(trace_path), "--video", str(video)]
    if len({m["frame"]["y"] + m["frame"]["height"] for m in markers}) <= 1:
        return subprocess.run(command, capture_output=True, text=True)
    records, evidence = [], []
    try:
        with tempfile.TemporaryDirectory(prefix="animation-video-sync-") as folder:
            for index, marker in enumerate(markers):
                projection = copy.deepcopy(trace)
                window = marker_window(marker, trace["environment"]["windowSize"])
                projection["environment"]["windowSize"] = window
                projection["syncMarkers"] = [marker]
                path = Path(folder) / f"marker-{index}.json"
                path.write_text(json.dumps(projection))
                result = subprocess.run(
                    [str(cli), "sync", "--trace", str(path), "--video", str(video)],
                    capture_output=True, text=True,
                )
                if result.returncode:
                    return subprocess.CompletedProcess(
                        command, result.returncode, stdout=result.stdout,
                        stderr=f"Sync marker {marker['name']}: {result.stderr}",
                    )
                record = json.loads(path.read_text())["videoSync"]
                records.append(record)
                evidence.append({"marker": marker["name"], "windowSize": window, "alignment": record})
        alignment = merge_alignments(records)
    except (ValueError, KeyError) as error:
        return subprocess.CompletedProcess(command, 2, stdout="", stderr=f"Video sync failed: {error}\n")
    trace["videoSync"] = alignment
    trace["artifacts"] = [a for a in trace.get("artifacts", []) if a["kind"] != "video"]
    trace["artifacts"].append({"kind": "video", "path": str(video)})
    trace_path.write_text(json.dumps(trace, indent=2))
    (trace_path.parent / "sync-markers.json").write_text(json.dumps(evidence, indent=2))
    return subprocess.CompletedProcess(command, 0, stderr="", stdout=(
        f"Aligned {alignment['matchedEdges']} marker transitions using each marker's window: "
        f"video time + {alignment['offset']:.6f} s = trace time, "
        f"error ≤ {alignment['errorBound'] * 1000:.0f} ms.\n"
    ))
