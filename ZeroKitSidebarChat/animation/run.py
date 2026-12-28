#!/usr/bin/env python3
"""Record ZeroKit Chat animations and evaluate them with the original Animation Testing checks."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import uuid

HERE = Path(__file__).resolve().parent
APP = HERE.parent
ROOT = APP.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "tests" / "animation"))
from measurement import callback_suite, combine_report  # noqa: E402

BUNDLE = "com.example.ZeroKitSidebarChat"
SCENARIOS = (
    "open-conversation", "open-then-close", "switch-during-open", "rotate-during-open",
    "type-draft", "open-scrub-curved", "open-scrub", "open-reverse", "close-then-reopen",
    "reselect-during-close", "expand-restore", "expand-reverse", "expand-restore-at-oldest",
    "expand-restore-in-history", "send-message", "contact-title", "contact-title-expanded",
)


def run(command, **kwargs):
    print("+", " ".join(str(c) for c in command), flush=True)
    subprocess.run([str(c) for c in command], check=True, **kwargs)


def binary(package, name):
    path = subprocess.check_output(
        ["swift", "build", "--package-path", str(package), "--show-bin-path"], text=True
    ).strip()
    return Path(path) / name


def build_exporter(library):
    """Compile the original check definitions for macOS without changing them."""
    key = hashlib.sha256(f"{ROOT}:{library}".encode()).hexdigest()[:12]
    package = Path(tempfile.gettempdir()) / f"zerokit-animation-checks-{key}"
    sources = package / "Sources" / "Export"
    sources.mkdir(parents=True, exist_ok=True)
    manifest = f"""// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Export",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: {json.dumps(str(library))})],
    targets: [.executableTarget(
        name: "Export",
        dependencies: [.product(name: "AnimationTesting", package: {json.dumps(library.name)})]
    )]
)
"""
    # SwiftPM derives a path dependency's identity from the package name.
    library_manifest = (library / "Package.swift").read_text()
    match = re.search(r'Package\(\s*name:\s*"([^"]+)"', library_manifest)
    if match:
        manifest = manifest.replace(
            f"package: {json.dumps(library.name)}", f"package: {json.dumps(match.group(1))}"
        )
    platform = re.search(r'\.macOS\(\s*("[^"]+"|\.v\d+)\s*\)', library_manifest)
    if platform:
        manifest = manifest.replace(".macOS(.v14)", f".macOS({platform.group(1)})")
    (package / "Package.swift").write_text(manifest)

    original = (ROOT / "SidebarChatApp" / "AnimationScenario.swift").read_text()
    cases = re.findall(r'^\s*case\s+\w+\s*=\s*"[^"]+"', original, flags=re.MULTILINE)
    if not cases:
        raise RuntimeError("Could not read the original animation scenarios")
    (sources / "Scenario.swift").write_text(
        "import AnimationTesting\n\nenum AnimationScenario: String, CaseIterable {\n"
        + "\n".join(cases) + "\n}\n"
    )
    files = sorted((ROOT / "SidebarChatApp").glob("AnimationScenario+*.swift"))
    files += [
        ROOT / "SidebarChatApp" / "AnimationThresholds.swift",
        ROOT / "TestingSupport" / "ChatTrace.swift",
        ROOT / "TestingSupport" / "MessageContinuityScopes.swift",
    ]
    for old in sources.glob("AnimationScenario+*.swift"):
        old.unlink()
    for file in files:
        link = sources / file.name
        if link.is_symlink() or link.exists():
            link.unlink()
        link.symlink_to(file)
    shutil.copyfile(HERE / "ExportChecks.swift", sources / "main.swift")
    run(["swift", "build", "--package-path", package, "--product", "Export"])
    return binary(package, "Export")


def record_headless(args, scenarios):
    if not args.skip_build:
        run(["swift", "build", "--package-path", APP, "--build-tests"])
    env = {
        **os.environ,
        "ZEROKIT_ANIMATION_OUTPUT": str(args.output),
        "ZEROKIT_ANIMATION_SCENARIOS": ",".join(scenarios),
        "ZEROKIT_ANIMATION_TIME_SCALE": str(args.time_scale),
    }
    if args.frames:
        env["ZEROKIT_ANIMATION_FRAMES"] = "1"
    run([
        "swift", "test", "--package-path", APP, "--skip-build",
        "--filter", "ChatAnimationRecordingTests",
    ], env=env)


def rotate(device, orientation):
    if shutil.which("sim-use"):
        command = ["sim-use", "ios", "rotate", orientation, "--device", device]
    elif shutil.which("axe"):
        value = "portrait" if orientation == "portrait" else "landscape-left"
        command = ["axe", "rotate", value, "--udid", device]
    else:
        raise RuntimeError("Rotating the simulator requires sim-use or axe")
    subprocess.run(command, check=True, stdout=subprocess.DEVNULL)


def record_ios(args, scenario, kind):
    out = args.output / scenario / kind
    out.mkdir(parents=True, exist_ok=True)
    container = Path(subprocess.check_output(
        ["xcrun", "simctl", "get_app_container", args.device, BUNDLE, "data"], text=True
    ).strip())
    folder = container / "tmp" / "AnimationTesting"
    shutil.rmtree(folder, ignore_errors=True)
    run_id = str(uuid.uuid4())
    env = {
        **os.environ,
        "SIMCTL_CHILD_ANIMATION_TESTING_SCENARIO": scenario,
        "SIMCTL_CHILD_ANIMATION_TESTING_RUN_ID": run_id,
        "SIMCTL_CHILD_ANIMATION_TESTING_RUN": kind,
        "SIMCTL_CHILD_ANIMATION_TESTING_TIME_SCALE": str(args.time_scale),
    }
    if args.reference_layout:
        env["SIMCTL_CHILD_ANIMATION_TESTING_REFERENCE_LAYOUT"] = "1"
    else:
        rotate(args.device, "landscape-left")
        time.sleep(1)

    video = None
    if args.record and kind == "geometry":
        video = subprocess.Popen([
            "xcrun", "simctl", "io", args.device, "recordVideo", "--codec=h264", "--force",
            str(out / "recording.mp4"),
        ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(1)
    try:
        run([
            "xcrun", "simctl", "launch", "--terminate-running-process", args.device, BUNDLE
        ], env=env, stdout=subprocess.DEVNULL)
        deadline = time.time() + args.timeout * args.time_scale
        ready = folder / f"{scenario}.ready"
        request = folder / "host-request"
        while time.time() < deadline:
            if request.exists():
                action = request.read_text().split()
                request.unlink()
                if len(action) == 2 and action[0] == "rotate":
                    rotate(args.device, action[1])
            try:
                if ready.read_text() == run_id:
                    shutil.copyfile(folder / f"{scenario}.json", out / "trace.json")
                    return
            except FileNotFoundError:
                pass
            time.sleep(0.05)
        raise RuntimeError(f"{scenario}: the app did not publish a trace before the timeout")
    finally:
        if video:
            video.send_signal(signal.SIGINT)
            video.wait(timeout=15)


def evaluate(args, trace, suite, out):
    result = subprocess.run([
        str(args.cli), "evaluate", "--trace", str(trace), "--suite", str(suite),
        "--report-dir", str(out),
    ], capture_output=True, text=True)
    (out / "evaluate.txt").write_text(result.stdout + result.stderr)
    report = out / "report.json"
    if result.returncode not in (0, 1, 2) or not report.exists():
        raise RuntimeError(f"Evaluator failed for {trace}: {result.stdout}{result.stderr}")
    return json.loads(report.read_text()), result.returncode


def rotation_overlapped(events):
    begin = next((e["time"] for e in events
                  if e["name"] == "transition.open" and e["kind"] == "begin"), None)
    end = next((e["time"] for e in events
                if e["name"] == "transition.open" and e["kind"] == "end"), None)
    portrait = next((e["time"] for e in events
                     if e["name"] == "state" and e["input"].get("orientation") == "portrait"), None)
    return None not in (begin, end, portrait) and begin < portrait < end


def evaluate_scenario(args, exporter, suites, scenario):
    base = args.output / scenario
    geometry = base / "geometry"
    trace_path = geometry / "trace.json"
    suite_path = geometry / "suite.json"
    run([exporter, "resolve", suites / f"{scenario}.suite.json", trace_path, suite_path])
    report, code = evaluate(args, trace_path, suite_path, geometry)
    trace = json.loads(trace_path.read_text())
    if trace["completion"]["status"] != "finished":
        raise RuntimeError(f"{scenario}: recording ended with {trace['completion']}")
    suite = json.loads(suite_path.read_text())
    callbacks = callback_suite(suite)
    if callbacks["checks"]:
        cadence = base / "cadence"
        cadence_suite = cadence / "suite.json"
        cadence_suite.write_text(json.dumps(callbacks, indent=2))
        error = None
        try:
            evaluate(args, cadence / "trace.json", cadence_suite, cadence)
        except (RuntimeError, OSError) as failure:
            error = str(failure)
        report, code = combine_report(geometry, report, cadence, error)
    if scenario == "rotate-during-open" and not rotation_overlapped(trace["events"]):
        code = 1 if code == 1 else 2
    if args.frames and not args.device:
        frames = geometry / "frames"
        if frames.exists() and shutil.which("ffmpeg"):
            subprocess.run([
                "ffmpeg", "-y", "-loglevel", "error", "-framerate", "60",
                "-i", str(frames / "%04d.jpg"), "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2",
                "-pix_fmt", "yuv420p", str(geometry / "recording.mp4"),
            ], check=True)
    return {
        "status": {0: "pass", 1: "fail", 2: "inconclusive"}.get(code, "error"),
        "exit": code,
        "checks": [
            {k: c.get(k) for k in ("id", "required", "status", "summary")}
            for c in report["results"]
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenario", action="append", choices=SCENARIOS,
                        help="Scenario to run; repeat for several. Defaults to all scenarios.")
    parser.add_argument("--device", help="Run in the installed iOS app on this simulator.")
    parser.add_argument("--reference-layout", action="store_true",
                        help="On iOS, host the 951 x 669 pt iPhone Duo layout inside the app.")
    parser.add_argument("--animation-testing", type=Path,
                        default=ROOT.parent / "swift-animation-testing",
                        help="Checkout of swift-animation-testing at the app's pinned version.")
    parser.add_argument("--cli", type=Path, help="Path to the animation-testing executable.")
    parser.add_argument("--output", type=Path, default=Path("/tmp/zerokit-animation-testing"))
    parser.add_argument("--time-scale", type=float, default=1)
    parser.add_argument("--timeout", type=float, default=30)
    parser.add_argument("--skip-build", action="store_true")
    parser.add_argument("--record", action="store_true", help="Record the iOS simulator screen.")
    parser.add_argument("--frames", action="store_true", help="Save headless frames and a video.")
    args = parser.parse_args()
    if args.time_scale <= 0:
        parser.error("--time-scale must be positive")
    if args.reference_layout and not args.device:
        parser.error("--reference-layout requires --device")
    args.output = args.output.resolve()
    args.animation_testing = args.animation_testing.resolve()
    if not (args.animation_testing / "Package.swift").exists():
        parser.error(f"Animation Testing checkout not found: {args.animation_testing}")
    if args.cli is None:
        args.cli = args.animation_testing / ".build" / "debug" / "animation-testing"
        if not args.cli.exists():
            run(["swift", "build", "--package-path", args.animation_testing,
                 "--product", "animation-testing"])
    args.cli = args.cli.resolve()
    scenarios = args.scenario or list(SCENARIOS)
    args.output.mkdir(parents=True, exist_ok=True)
    for scenario in scenarios:
        shutil.rmtree(args.output / scenario, ignore_errors=True)

    exporter = build_exporter(args.animation_testing)
    suites = args.output / "original-suites"
    run([exporter, "export", suites])

    results = {}
    if not args.device:
        record_headless(args, scenarios)
    for scenario in scenarios:
        try:
            if args.device:
                record_ios(args, scenario, "geometry")
                suite = json.loads((suites / f"{scenario}.suite.json").read_text())
                if callback_suite(suite)["checks"]:
                    record_ios(args, scenario, "cadence")
            result = evaluate_scenario(args, exporter, suites, scenario)
        except (RuntimeError, OSError, subprocess.CalledProcessError) as failure:
            result = {"status": "error", "exit": 2, "error": str(failure), "checks": []}
        results[scenario] = result
        print(f"{scenario}: {result['status']}", flush=True)
        if "error" in result:
            print("  " + result["error"])
        for check in result["checks"]:
            if check["status"] != "pass":
                required = "" if check["required"] else " (optional)"
                print(f"  {check['status']}{required}: {check['id']}: {check['summary']}")

    summary = {
        "mode": "ios" if args.device else "headless",
        "referenceLayout": bool(args.reference_layout or not args.device),
        "timeScale": args.time_scale,
        "scenarios": results,
    }
    (args.output / "summary.json").write_text(json.dumps(summary, indent=2))
    passed = sum(r["status"] == "pass" for r in results.values())
    print(f"{passed}/{len(results)} scenarios passed. Results: {args.output / 'summary.json'}")
    codes = [r["exit"] for r in results.values()]
    sys.exit(1 if 1 in codes else 2 if any(codes) else 0)


if __name__ == "__main__":
    main()
