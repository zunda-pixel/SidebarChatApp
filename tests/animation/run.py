#!/usr/bin/env python3
"""Run Animation Testing scenarios on a simulator and evaluate the traces.

Each run launches the installed app with ANIMATION_TESTING_SCENARIO, waits for the
trace, optionally records and aligns a 60 fps video, and evaluates the trace with
the scenario's suite using the `animation-testing` CLI. Exit status is the worst
result: 0 pass, 1 fail, 2 inconclusive or unsupported.
"""
import argparse
import collections
import copy
import json
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import time
import uuid

from video_sync import sync_recording
from measurement import callback_suite, combine_report

ROOT = Path(__file__).resolve().parents[2]
BUNDLE = "com.example.SidebarChatApp"
SCENARIOS = ("open-conversation", "open-then-close", "switch-during-open", "rotate-during-open", "type-draft", "open-scrub-curved",
             "open-scrub", "open-reverse", "close-then-reopen", "reselect-during-close", "expand-restore", "expand-reverse", "expand-restore-at-oldest", "expand-restore-in-history",
             "send-message", "contact-title", "contact-title-expanded")


def results_ready(marker, run_id):
    try:
        return marker.read_text() == run_id
    except FileNotFoundError:
        return False


def default_cli():
    return ROOT.parent / "swift-animation-testing" / ".build" / "debug" / "animation-testing"


def container(device):
    return Path(subprocess.check_output(
        ["xcrun", "simctl", "get_app_container", device, BUNDLE, "data"], text=True).strip())


def device_copy(args, source, destination):
    result = subprocess.run(
        ["xcrun", "devicectl", "device", "copy", "from", "--device", args.device, "--domain-type", "appDataContainer",
         "--domain-identifier", BUNDLE, "--source", source, "--destination", str(destination)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return result.returncode == 0 and Path(destination).exists()


def run_on_device(args, scenario, index, out, environment):
    """Runs one scenario on a physical device with devicectl. Video is not recorded here."""
    for name in ("trace.json", "suite.json", "ready"):
        (out / name).unlink(missing_ok=True)
    instruments = None
    if args.xctrace:
        # Animation Hitches needs a physical device; it adds hitch and hang tables.
        command = ["xcrun", "xctrace", "record", "--template", "Animation Hitches", "--instrument", "os_signpost",
                   "--device", args.device, "--time-limit", f"{int(args.timeout) + 90}s", "--output", str(out / "run.trace")]
        for key, value in environment.items():
            command += ["--env", f"{key.removeprefix('SIMCTL_CHILD_')}={value}"]
        instruments = subprocess.Popen(command + ["--launch", "--", BUNDLE], stdin=subprocess.DEVNULL,
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        env = {key.replace("SIMCTL_CHILD_", "DEVICECTL_CHILD_"): value for key, value in environment.items()}
        subprocess.run(["xcrun", "devicectl", "device", "process", "launch", "--device", args.device,
                        "--terminate-existing", BUNDLE], env={**dict(__import__("os").environ), **env},
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.time() + args.timeout + (60 if args.xctrace else 0)
    time.sleep(4)
    while time.time() < deadline:
        if (device_copy(args, f"tmp/AnimationTesting/{scenario}.ready", out / "ready")
                and results_ready(out / "ready", environment["SIMCTL_CHILD_ANIMATION_TESTING_RUN_ID"])):
            if device_copy(args, f"tmp/AnimationTesting/{scenario}.json", out / "trace.json"):
                break
        time.sleep(1)
    if instruments:
        time.sleep(1)
        instruments.send_signal(signal.SIGINT)
        instruments.wait(timeout=240)
    if not (out / "trace.json").exists():
        return False
    copied = device_copy(args, f"tmp/AnimationTesting/{scenario}.suite.json", out / "suite.json")
    if instruments and (out / "run.trace").exists():
        imported = subprocess.run(
            [str(args.cli), "import-instruments", "--trace", str(out / "trace.json"), "--xctrace", str(out / "run.trace"),
             "--anchor", "transition.open", "--subsystem", "com.example.SidebarChatApp",
             "--category", "AnimationTesting", "--process", "SidebarChatApp"],
            capture_output=True, text=True)
        (out / "import.txt").write_text(imported.stdout + imported.stderr)
    return copied


def run_once(args, scenario, index, out):
    out.mkdir(parents=True, exist_ok=True)
    run_id = str(uuid.uuid4())
    if args.physical:
        environment = {"SIMCTL_CHILD_ANIMATION_TESTING_SCENARIO": scenario, "SIMCTL_CHILD_ANIMATION_TESTING_RUN_ID": run_id, "SIMCTL_CHILD_ANIMATION_TESTING_RUN": "geometry"}
        if args.performance or args.cadence_only:
            environment["SIMCTL_CHILD_ANIMATION_TESTING_RUN"] = "performance" if args.performance else "cadence"
        if args.defect:
            environment["SIMCTL_CHILD_ANIMATION_TESTING_DEFECT"] = args.defect
        if not run_on_device(args, scenario, index, out, environment):
            return {"run": index, "status": "inconclusive", "error": "no trace copied from the device before the timeout"}
        return evaluate_run(args, index, out, [], xctrace=args.xctrace)
    folder = container(args.device) / "tmp" / "AnimationTesting"
    shutil.rmtree(folder, ignore_errors=True)
    environment = {"SIMCTL_CHILD_ANIMATION_TESTING_SCENARIO": scenario, "SIMCTL_CHILD_ANIMATION_TESTING_RUN_ID": run_id, "SIMCTL_CHILD_ANIMATION_TESTING_RUN": "geometry"}
    if args.defect:
        environment["SIMCTL_CHILD_ANIMATION_TESTING_DEFECT"] = args.defect
    if args.performance or args.cadence_only:
        environment["SIMCTL_CHILD_ANIMATION_TESTING_RUN"] = "performance" if args.performance else "cadence"
    if args.time_scale != 1:
        environment["SIMCTL_CHILD_ANIMATION_TESTING_TIME_SCALE"] = str(args.time_scale)
    if scenario == "rotate-during-open" and args.rotation_latency:
        environment["SIMCTL_CHILD_ANIMATION_TESTING_ROTATION_LATENCY"] = str(args.rotation_latency)
    recorder = None
    video = out / "recording.mp4"
    if args.record:
        recorder = subprocess.Popen(
            ["sim-use", "record-video", "--device", args.device, "--fps", "60", "--quality", "100",
             "--scale", str(getattr(args, "video_scale", 1)), "--output", str(video)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(1.5)
    instruments = None
    if args.xctrace:
        # Launch under Instruments so a failing run keeps a trace for manual analysis.
        app = subprocess.check_output(["xcrun", "simctl", "get_app_container", args.device, BUNDLE, "app"], text=True).strip()
        subprocess.run(["xcrun", "simctl", "terminate", args.device, BUNDLE], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        command = ["xcrun", "xctrace", "record", "--template", "Time Profiler", "--instrument", "os_signpost",
                   "--device", args.device, "--time-limit", f"{int(args.timeout) + 90}s", "--output", str(out / "run.trace")]
        for key, value in environment.items():
            command += ["--env", f"{key.removeprefix('SIMCTL_CHILD_')}={value}"]
        instruments = subprocess.Popen(command + ["--launch", "--", app], stdin=subprocess.DEVNULL,
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", args.device, BUNDLE],
                       env={**environment, **dict(__import__("os").environ)}, check=True, stdout=subprocess.DEVNULL)
    trace = folder / f"{scenario}.json"
    request = folder / "host-request"
    # Instruments takes a while to load its template before it launches the app.
    deadline = time.time() + args.timeout + (60 if args.xctrace else 0)
    rotated = False
    ready = folder / f"{scenario}.ready"
    while not results_ready(ready, run_id) and time.time() < deadline:
        if request.exists():
            # The app asks the host for steps it cannot perform itself, such as rotating the simulator.
            action = request.read_text().split()
            request.unlink()
            if len(action) == 2 and action[0] == "rotate":
                subprocess.run(["sim-use", "ios", "rotate", action[1], "--device", args.device],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                rotated = True
            continue
        time.sleep(0.02 if scenario == "rotate-during-open" else 0.25)
    time.sleep(0.3)
    if rotated:
        subprocess.run(["xcrun", "simctl", "terminate", args.device, BUNDLE], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["sim-use", "ios", "rotate", "landscape-left", "--device", args.device],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(1)
    if recorder:
        recorder.send_signal(signal.SIGINT)
        recorder.wait(timeout=30)
    if instruments:
        # Stop recording once the scenario has written its trace; xctrace then saves run.trace.
        instruments.send_signal(signal.SIGINT)
        instruments.wait(timeout=180)
    if args.rotate_back:
        subprocess.run(["xcrun", "simctl", "terminate", args.device, BUNDLE], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if not results_ready(ready, run_id) or not trace.exists():
        return {"run": index, "status": "inconclusive", "error": "completed trace and suite were not published before the timeout"}
    shutil.copy(trace, out / "trace.json")
    shutil.copy(folder / f"{scenario}.suite.json", out / "suite.json")
    if args.record:
        sync = sync_recording(args.cli, out / "trace.json", video)
        (out / "sync.txt").write_text(sync.stdout + sync.stderr)
    evidence = []
    if args.record:
        evidence += ["--evidence", f"video={video}"]
    result = evaluate_run(args, index, out, evidence, xctrace=args.xctrace)
    if args.record and sync.returncode and result["status"] != "fail":
        result.update(status="inconclusive", exit=2, error="Recording could not be aligned; see sync.txt")
    return result


def rotation_overlapped_open(events):
    # Probe samples can be backdated to a display callback. Compare timestamps,
    # and reject a second portrait sample if the first one predates selection.
    def first(name, kind, orientation=None):
        return min((event["time"] for event in events
                    if event["name"] == name and event["kind"] == kind
                    and (orientation is None or event["input"].get("orientation") == orientation)),
                   default=None)

    begin = first("transition.open", "begin")
    end = first("transition.open", "end")
    portrait = first("state", "state", "portrait")
    return None not in (begin, end, portrait) and begin < portrait < end


def evaluate_run(args, index, out, evidence, xctrace=False):
    if xctrace and (out / "run.trace").exists():
        signposts = subprocess.run([str(args.cli), "signposts", "--xctrace", str(out / "run.trace"),
                                    "--subsystem", "com.example.SidebarChatApp", "--output", str(out / "signposts.json")],
                                   capture_output=True, text=True)
        (out / "signposts.txt").write_text(signposts.stdout + signposts.stderr)
        evidence += ["--evidence", f"instruments={out / 'run.trace'}", "--evidence", f"signposts={out / 'signposts.json'}"]
    for name in ("report.json", "report.txt"):
        (out / name).unlink(missing_ok=True)
    expected = getattr(args, "expect_slow_animations", None)
    if expected:
        actual = json.loads((out / "trace.json").read_text())["environment"]["slowAnimations"]["state"]
        if actual != expected:
            return {"run": index, "status": "inconclusive", "exit": 2, "checks": {},
                    "error": f"Expected Slow Animations {expected}; captured {actual}"}
    evaluate = subprocess.run(
        [str(args.cli), "evaluate", "--trace", str(out / "trace.json"), "--suite", str(out / "suite.json"),
         "--report-dir", str(out)] + evidence, capture_output=True, text=True)
    if evaluate.stderr:
        (out / "evaluate-error.txt").write_text(evaluate.stderr)
    if evaluate.returncode not in (0, 1, 2) or not (out / "report.json").exists():
        return {"run": index, "status": "inconclusive", "exit": 2,
                "error": "Evaluator did not produce a fresh report", "checks": {}}
    report = json.loads((out / "report.json").read_text())
    code = evaluate.returncode
    trace = json.loads((out / "trace.json").read_text())
    if (code == 0 and trace["scenario"]["id"] == "rotate-during-open"
            and not rotation_overlapped_open(trace["events"])):
        return {"run": index, "status": "inconclusive", "exit": 2,
                "checks": {"conversation-kept-after-rotation": "inconclusive"},
                "error": "The first portrait sample did not occur during the opening animation"}
    suite = json.loads((out / "suite.json").read_text())
    if trace["runKind"] == "functional" and callback_suite(suite)["checks"]:
        cadence_args = copy.copy(args)
        cadence_args.cadence_only = True
        cadence_args.performance = False
        cadence_args.record = False
        cadence_args.xctrace = False
        cadence_args.rotate_back = False
        cadence_out = out / "cadence"
        shutil.rmtree(cadence_out, ignore_errors=True)
        error = None
        try:
            measured = run_once(cadence_args, trace["scenario"]["id"], index, cadence_out)
            error = measured.get("error")
        except (ValueError, OSError, subprocess.CalledProcessError) as failure:
            error = str(failure)
        report, code = combine_report(out, report, cadence_out, error)
    status = {0: "pass", 1: "fail", 2: "inconclusive"}.get(code, "error")
    return {"run": index, "status": status, "exit": code,
            "checks": {r["id"]: r["status"] for r in (report or {}).get("results", [])}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--scenario", choices=SCENARIOS, required=True)
    parser.add_argument("--runs", type=int, default=1)
    parser.add_argument("--defect", help="Experimental defect; needs a build with ANIMATION_TESTING_DEFECTS")
    parser.add_argument("--performance", action="store_true", help="Record events only, without geometry sampling")
    parser.add_argument("--record", action="store_true", help="Record a 60 fps video and align it with the trace")
    parser.add_argument("--video-scale", type=float, default=1,
                        help="sim-use recording scale (0.1–1); does not affect screenshots or geometry checks")
    parser.add_argument("--physical", action="store_true",
                        help="Run on a connected physical device with devicectl (no video or host rotation)")
    parser.add_argument("--warm-up", type=int, default=0, help="Unrecorded runs before the measured runs")
    parser.add_argument("--xctrace", action="store_true",
                        help="Launch under Instruments (Time Profiler and os_signpost) and keep run.trace as evidence")
    parser.add_argument("--rotate-back", action="store_true", help="Terminate the app after each run")
    parser.add_argument("--rotation-latency", type=float, default=0,
                        help="Measured host rotation delay in seconds for normal-speed rotate-during-open")
    parser.add_argument("--output", type=Path, default=Path("/tmp/animation-testing"))
    parser.add_argument("--cli", type=Path, default=default_cli())
    parser.add_argument("--timeout", type=float, default=20)
    parser.add_argument("--expect-slow-animations", choices=["enabled", "disabled"],
                        help="Reject a capture whose measured animation speed has the wrong Slow Animations state")
    parser.add_argument("--time-scale", type=float, default=1,
                        help="Stretch step times, e.g. 10 with Simulator Slow Animations enabled (simulator only)")
    parser.set_defaults(cadence_only=False)
    args = parser.parse_args()
    if args.rotation_latency:
        if args.physical or args.scenario != "rotate-during-open" or args.time_scale != 1:
            parser.error("--rotation-latency requires normal-speed rotate-during-open on a simulator")
        if not 0 < args.rotation_latency < args.timeout:
            parser.error("--rotation-latency must be positive and shorter than the timeout")
    if not 0.1 <= args.video_scale <= 1:
        parser.error("--video-scale must be between 0.1 and 1")
    # Allow the command to start before selection without shortening trace collection.
    args.timeout = args.timeout * args.time_scale + args.rotation_latency
    if not args.cli.exists():
        sys.exit(f"Build the CLI first: swift build --package-path {args.cli.parents[2]}")

    for index in range(1, args.warm_up + 1):
        run_once(args, args.scenario, index, args.output / f"warm-up-{index:02d}")
        print(f"warm-up {index} done", flush=True)
    results = []
    for index in range(1, args.runs + 1):
        result = run_once(args, args.scenario, index, args.output / f"run-{index:02d}")
        results.append(result)
        print(f"run {index}: {result['status']} {result.get('error', result.get('checks'))}", flush=True)
    per_check = collections.defaultdict(collections.Counter)
    for result in results:
        for check, status in result.get("checks", {}).items():
            per_check[check][status] += 1
    summary = {"scenario": args.scenario, "defect": args.defect, "runs": len(results),
               "statuses": collections.Counter(r["status"] for r in results),
               "perCheck": {check: dict(counter) for check, counter in sorted(per_check.items())}, "results": results}
    (args.output / "summary.json").write_text(json.dumps(summary, indent=2))
    print(json.dumps({k: summary[k] for k in ("scenario", "defect", "runs", "statuses", "perCheck")}, indent=2))
    worst = max((r.get("exit", 2) for r in results), key=lambda code: {0: 0, 2: 1, 1: 2}.get(code, 3), default=2)
    sys.exit(worst if worst in (0, 1, 2) else 2)


if __name__ == "__main__":
    main()
