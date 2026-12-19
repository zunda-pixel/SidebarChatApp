#!/usr/bin/env python3
"""Run the UI tests on iPhone Duo simulators in each orientation and appearance.

The UI tests run in the orientation and appearance the simulator is in, and XCUIDevice cannot
rotate the iPhone Duo simulator. This script sets each combination, fixes the status bar at 9:41
so screenshots do not depend on the clock or battery, runs the tests and restores the simulators.

Pass several simulators to run in parallel. The app is built once. Each test class in each
combination is one job, and every simulator takes the next job when it is free. Tests named
testPortrait… or testLandscape… are left out of the other orientation instead of launching the app
to skip. Animation timing captures run on one simulator after the other jobs finish.

    python3 tests/ui_snapshots.py --device "$DUO_1" "$DUO_2" "$DUO_3"
    python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE"
    python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --orientation portrait --appearance dark
    python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --only AppScreenSnapshotTests

A missing reference image is recorded and fails its test once; run again to compare. Exit status
is 0 when every job passes and 1 otherwise. Result bundles are left in --output. Simulators that
were shut down are booted and stay booted.
"""
import argparse
import json
import plistlib
from pathlib import Path
import queue
import re
import subprocess
import sys
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
TARGET = "SidebarChatAppUITests"
ORIENTATIONS = {"portrait": "portrait", "landscape": "landscape-left"}
OTHER = {"portrait": "Landscape", "landscape": "Portrait"}
ANIMATION_SUITE = "AnimationIntegrationTests"
HINGE_TEST = "testLandscapeHingePreservesConversation(_:)"


def run(*command, check=True):
    return subprocess.run(command, check=check, capture_output=True, text=True)


def current_appearance(device):
    return run("xcrun", "simctl", "ui", device, "appearance").stdout.strip()


def test_classes():
    """Swift Testing suites, including parameterized tests."""
    classes = {}
    for source in sorted((ROOT / TARGET).glob("*.swift")):
        text = source.read_text()
        name = re.search(r"^(?:final class|struct) (\w+)\s*[:{]", text, re.MULTILINE)
        methods = re.findall(r"^\s*func (test\w+)\(([^)]*)\)", text, re.MULTILINE)
        tests = []
        for method, parameters in methods:
            if name and "@Suite" in text:
                labels = [p.split(":", 1)[0].strip().split()[0] + ":"
                          for p in parameters.split(",") if ":" in p]
                method += "(" + "".join(labels) + ")"
            tests.append(method)
        if name and tests:
            classes[name.group(1)] = tests
    return classes


def make_jobs(orientations, appearances, only):
    """Jobs with the most tests first, so the simulators finish at about the same time."""
    classes = test_classes()
    if only and "/" in only:
        suite, method = only.split("/", 1)
        selector = next((m for m in classes.get(suite, [])
                         if m == method or m.split("(", 1)[0] == method), method)
        only = f"{suite}/{selector}"
        return [(appearance, orientation, only, []) for appearance in appearances for orientation in orientations]
    if only:
        classes = {only: classes.get(only, [])}
    jobs = []
    for appearance in appearances:
        for orientation in orientations:
            for name, tests in classes.items():
                skipped = [test for test in tests if test.startswith("test" + OTHER[orientation])]
                if tests and len(skipped) == len(tests):
                    continue
                if name == ANIMATION_SUITE:
                    jobs.append((len(tests) - len(skipped) - 1, appearance, orientation, name, skipped + [HINGE_TEST]))
                    jobs.append((1, appearance, orientation, f"{name}/{HINGE_TEST}", []))
                else:
                    jobs.append((len(tests) - len(skipped), appearance, orientation, name, skipped))
    jobs.sort(key=lambda job: -job[0])
    return [job[1:] for job in jobs]


def is_animation_capture(suite):
    return suite.split("/", 1)[0] == ANIMATION_SUITE and suite != f"{ANIMATION_SUITE}/{HINGE_TEST}"


def job_stages(planned, devices):
    ordinary = [job for job in planned if not is_animation_capture(job[2])]
    captures = [job for job in planned if is_animation_capture(job[2])]
    return [(ordinary, devices), (captures, devices[:1])]


def test_run_for_suite(source, suite, output):
    if not is_animation_capture(suite):
        return source
    data = plistlib.loads(source.read_bytes())
    target = data[TARGET]
    # Automatic XCTest movies contend with the in-process timing probe.
    target["SystemAttachmentLifetime"] = "keepNever"
    target["UITargetAppMainThreadCheckerEnabled"] = False
    target["UITargetAppPerformanceAntipatternCheckerEnabled"] = False
    # Xcode 27 launches UI apps from RuntimeDiagnosticsPolicy, ahead of legacy flags.
    policy = target.setdefault("RuntimeDiagnosticsPolicy", {})
    for checker in ("XCTMainThreadCheckerDetectionPolicy", "XCTThreadPerformanceCheckerRuntimeIssueDetectionPolicy"):
        policy.setdefault(checker, {"severity": 1})["detectionEnabled"] = False
    for key in ("EnvironmentVariables", "TestingEnvironmentVariables", "UITargetAppEnvironmentVariables"):
        environment = target.get(key, {})
        libraries = environment.get("DYLD_INSERT_LIBRARIES", "").split(":")
        retained = [p for p in libraries if p and Path(p).name not in {"libMainThreadChecker.dylib", "libRPAC.dylib"}]
        if retained:
            environment["DYLD_INSERT_LIBRARIES"] = ":".join(retained)
        else:
            environment.pop("DYLD_INSERT_LIBRARIES", None)
    # Copies live beside the results, so retain the build's original path expansion.
    def expand(value):
        if isinstance(value, str):
            return value.replace("__TESTROOT__", str(source.parent.resolve()))
        if isinstance(value, list):
            return [expand(v) for v in value]
        if isinstance(value, dict):
            return {k: expand(v) for k, v in value.items()}
        return value
    destination = output / "animation-measurements.xctestrun"
    destination.write_bytes(plistlib.dumps(expand(data)))
    return destination


def test_summary(bundle):
    summary = run("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(bundle), check=False)
    try:
        return json.loads(summary.stdout)
    except (ValueError, KeyError):
        return {}


def prepare(device, display):
    if run("xcrun", "simctl", "bootstatus", device, "-b", check=False).returncode != 0:
        raise SystemExit(f"Could not boot simulator {device}")
    run("sim-use", "ios", "fold", "open" if display == "inner" else "closed", "--device", device)
    run("xcrun", "simctl", "status_bar", device, "override", "--time", "9:41",
        "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
        "--batteryState", "charged", "--batteryLevel", "100")


def work(device, jobs, xctestrun, output, results, lock, capture_xctestrun):
    state = (None, None)
    while True:
        try:
            appearance, orientation, filter_, skipped = jobs.get_nowait()
        except queue.Empty:
            return
        if state[0] != appearance:
            run("xcrun", "simctl", "ui", device, "appearance", appearance)
        if state != (appearance, orientation):
            run("sim-use", "ios", "rotate", ORIENTATIONS[orientation], "--device", device)
            time.sleep(1)
        state = (appearance, orientation)
        name = f"{orientation}-{appearance}-{filter_.replace('/', '-')}"
        bundle = output / f"{name}.xcresult"
        subprocess.run(["rm", "-rf", str(bundle)], check=True)
        started = time.monotonic()
        prepared = capture_xctestrun if is_animation_capture(filter_) else xctestrun
        test = subprocess.run(
            ["xcodebuild", "test-without-building", "-xctestrun", str(prepared),
             "-destination", f"id={device}", f"-only-testing:{TARGET}/{filter_}",
             *[f"-skip-testing:{TARGET}/{filter_}/{skip}" for skip in skipped],
             "-resultBundlePath", str(bundle)],
            capture_output=True, text=True)
        (output / f"{name}.log").write_text(test.stdout + test.stderr)
        lines = [line for line in test.stdout.splitlines() if " error: " in line or "' failed (" in line or "recorded an issue" in line]
        # Reject skipped or empty runs as well as failed requirements.
        summary = test_summary(bundle)
        skips = summary.get("skippedTests", 0)
        if skips:
            lines.append(f"{skips} tests skipped. Check that the simulator rotated to {orientation}.")
        passed = (test.returncode == 0 and skips == 0
                  and summary.get("result") == "Passed" and summary.get("passedTests", 0) > 0)
        with lock:
            results[name] = passed
            status = "pass" if passed else "FAIL"
            print(f"{orientation:9s} {appearance:5s} {filter_:28s} {status}  "
                  f"{time.monotonic() - started:4.0f} s  {device[:8]}  {bundle}", flush=True)
            for line in lines:
                print("    " + line.split(": error: ")[-1][:240], flush=True)


def require_clean_build(result, log_path):
    build_log = result.stdout + result.stderr
    log_path.write_text(build_log)
    # This host's build service has emitted compiler errors while returning zero.
    # Reject those artifacts instead of testing a previously built application.
    if (result.returncode != 0 or "** TEST BUILD SUCCEEDED **" not in build_log
            or re.search(r"(?m)^error:|^.*: error:", build_log)):
        raise SystemExit(f"Build did not succeed cleanly; see {log_path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--device", required=True, nargs="+",
                        help="iPhone Duo simulator UDIDs. Jobs are shared between them.")
    parser.add_argument("--display", choices=["inner", "cover"], default="inner")
    parser.add_argument("--orientation", choices=[*ORIENTATIONS, "both"], default="both")
    parser.add_argument("--appearance", choices=["light", "dark", "both"], default="both")
    parser.add_argument("--only", help=f"Test class/suite or suite/test, for -only-testing:{TARGET}/<value>")
    parser.add_argument("--output", type=Path, default=Path("/tmp/sidebar-chat-ui-tests"))
    parser.add_argument("--derived-data", type=Path, default=ROOT / "DerivedData",
                        help="Isolate build products and compiler caches for this verification")
    parser.add_argument("--cloned-source-packages", type=Path,
                        help="Reuse an existing checkout of the pinned package revisions")
    args = parser.parse_args()

    orientations = list(ORIENTATIONS) if args.orientation == "both" else [args.orientation]
    appearances = ["light", "dark"] if args.appearance == "both" else [args.appearance]
    args.output.mkdir(parents=True, exist_ok=True)
    planned = make_jobs(orientations, appearances, args.only)
    started = time.monotonic()
    results = {}
    original = {}
    products = args.derived_data / "Build" / "Products"
    try:
        for device in args.device:
            prepare(device, args.display)
            original[device] = current_appearance(device)
        for stale in products.glob("*iphonesimulator*.xctestrun"):
            stale.unlink()
        package_arguments = (["-clonedSourcePackagesDirPath", str(args.cloned_source_packages),
                              "-disableAutomaticPackageResolution"] if args.cloned_source_packages else [])
        build = subprocess.run(
            ["xcodebuild", "-project", str(ROOT / "SidebarChatApp.xcodeproj"), "-scheme", "SidebarChatApp",
             "-destination", f"id={args.device[0]}", "-derivedDataPath", str(args.derived_data),
             # UIKit restores dragged split widths independently of the app's launch arguments.
             "SIDEBAR_CHAT_BUNDLE_SUFFIX=.uitests", *package_arguments, "build-for-testing"], capture_output=True, text=True)
        require_clean_build(build, args.output / "build.log")
        xctestrun = next(products.glob("*iphonesimulator*.xctestrun"))
        capture_xctestrun = (test_run_for_suite(xctestrun, ANIMATION_SUITE, args.output)
                            if any(is_animation_capture(job[2]) for job in planned) else xctestrun)
        lock = threading.Lock()
        for stage, devices in job_stages(planned, args.device):
            if not stage:
                continue
            jobs = queue.Queue()
            for job in stage:
                jobs.put(job)
            workers = [threading.Thread(
                target=work, args=(device, jobs, xctestrun, args.output, results, lock, capture_xctestrun)
            ) for device in devices]
            for worker in workers:
                worker.start()
            for worker in workers:
                worker.join()
    finally:
        for device in args.device:
            run("xcrun", "simctl", "status_bar", device, "clear", check=False)
            if device in original:
                run("xcrun", "simctl", "ui", device, "appearance", original[device], check=False)
            run("sim-use", "ios", "rotate", "landscape-left", "--device", device, check=False)
    print(f"{sum(results.values())} of {len(planned)} jobs passed in {time.monotonic() - started:.0f} s", flush=True)
    if len(results) != len(planned):
        print(f"{len(planned) - len(results)} jobs did not finish.", flush=True)
    sys.exit(0 if planned and sum(results.values()) == len(planned) else 1)


if __name__ == "__main__":
    main()
