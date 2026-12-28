#!/usr/bin/env python3
"""Run the ZeroKit app's UI and snapshot tests on iOS simulators.

    python3 ui_tests.py --device <simulator-udid>
    python3 ui_tests.py --device <simulator-udid> --orientation portrait --appearance light
    python3 ui_tests.py --device <simulator-udid> --only ZeroKitSnapshotTests

Reference snapshots are compared by default. Use --record only to create or intentionally update
references, then review the images before committing them.
"""
import argparse
import concurrent.futures
from datetime import datetime
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parent
TARGET = "ZeroKitSidebarChatUITests"


def run(*command, check=True):
    return subprocess.run(command, check=check, capture_output=True, text=True)


def summary(bundle):
    result = run("xcrun", "xcresulttool", "get", "test-results", "summary",
                 "--path", str(bundle), check=False)
    try:
        return json.loads(result.stdout)
    except ValueError:
        return {}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--device", required=True, nargs="+", help="Simulator UDIDs")
    parser.add_argument("--orientation", choices=["portrait", "landscape", "both"], default="both")
    parser.add_argument("--appearance", choices=["light", "dark", "both"], default="both")
    parser.add_argument("--only", action="append", help="Suite or suite/test; may be repeated")
    parser.add_argument("--parallel", action="store_true", help="Run tests on the specified simulators concurrently")
    parser.add_argument("--record", action="store_true", help="Record reference snapshots")
    parser.add_argument("--output", type=Path, default=Path("/tmp/zerokit-ui-tests"))
    parser.add_argument("--derived-data", type=Path, default=ROOT / "DerivedData")
    args = parser.parse_args()

    orientations = ["portrait", "landscape"] if args.orientation == "both" else [args.orientation]
    appearances = ["light", "dark"] if args.appearance == "both" else [args.appearance]
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    derived = args.derived_data.resolve()
    products = derived / "Build" / "Products"
    original = {}
    results = []
    only = args.only or (["ZeroKitSnapshotTests"] if args.record else [])

    try:
        for device in args.device:
            if run("xcrun", "simctl", "bootstatus", device, "-b", check=False).returncode != 0:
                raise SystemExit(f"Could not boot simulator {device}")
            original[device] = run("xcrun", "simctl", "ui", device, "appearance").stdout.strip()
            run("xcrun", "simctl", "status_bar", device, "override", "--time", datetime(2026, 1, 1, 9, 41).astimezone().strftime("%Y-%m-%dT%H:%M:%S.000%z"),
                "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
                "--batteryState", "charged", "--batteryLevel", "100")

        for stale in products.glob("*iphonesimulator*.xctestrun"):
            stale.unlink()
        build = subprocess.run(
            ["xcodebuild", "-project", str(ROOT / "ZeroKitSidebarChat.xcodeproj"),
             "-scheme", "ZeroKitSidebarChat", "-destination", f"id={args.device[0]}",
             "-derivedDataPath", str(derived), "build-for-testing"],
            capture_output=True, text=True)
        log = build.stdout + build.stderr
        (output / "build.log").write_text(log)
        if (build.returncode != 0 or "** TEST BUILD SUCCEEDED **" not in log
                or re.search(r"(?m)^error:|^.*: error:", log)):
            raise SystemExit(f"Build did not succeed cleanly; see {output / 'build.log'}")
        manifests = list(products.glob("*iphonesimulator*.xctestrun"))
        if len(manifests) != 1:
            raise SystemExit(f"Expected one test manifest in {products}, found {len(manifests)}")

        def run_device(device):
            for orientation in orientations:
                for appearance in appearances:
                    run("xcrun", "simctl", "ui", device, "appearance", appearance)
                    name = f"{device[:8]}-{orientation}-{appearance}"
                    bundle = output / f"{name}.xcresult"
                    subprocess.run(["rm", "-rf", str(bundle)], check=True)
                    env = os.environ.copy()
                    env["TEST_RUNNER_ZEROKIT_UI_ORIENTATION"] = orientation
                    env["TEST_RUNNER_ZEROKIT_UI_APPEARANCE"] = appearance
                    env["TEST_RUNNER_ZEROKIT_RECORD_SNAPSHOTS"] = "1" if args.record else "0"
                    command = [
                        "xcodebuild", "test-without-building", "-xctestrun", str(manifests[0]),
                        "-destination", f"id={device}", "-parallel-testing-enabled", "NO",
                        "-resultBundlePath", str(bundle),
                    ]
                    filters = only or [None]
                    for item in filters:
                        if item and "/" in item and not item.endswith(")"):
                            item += "()"
                        command.append(f"-only-testing:{TARGET}" + (f"/{item}" if item else ""))
                    started = time.monotonic()
                    print(f"Running {name}...", flush=True)
                    with (output / f"{name}.log").open("w") as stream:
                        test = subprocess.run(command, env=env, stdout=stream, stderr=subprocess.STDOUT)
                    data = summary(bundle)
                    passed = (test.returncode == 0 and data.get("result") == "Passed"
                              and data.get("passedTests", 0) > 0 and data.get("skippedTests", 0) == 0)
                    results.append(passed)
                    print(f"{name}: {'pass' if passed else 'FAIL'} "
                          f"({data.get('passedTests', 0)} passed, {data.get('failedTests', 0)} failed, "
                          f"{data.get('skippedTests', 0)} skipped) in {time.monotonic() - started:.0f} s; "
                          f"{bundle}", flush=True)
                    for failure in data.get("testFailures", []):
                        print(f"    {failure.get('testName', '')}: {failure.get('failureText', '')[:500]}",
                              flush=True)

        if args.parallel:
            with concurrent.futures.ThreadPoolExecutor(max_workers=len(args.device)) as pool:
                list(pool.map(run_device, args.device))
        else:
            for device in args.device:
                run_device(device)
    finally:
        for device in original:
            run("xcrun", "simctl", "status_bar", device, "clear", check=False)
            run("xcrun", "simctl", "ui", device, "appearance", original[device], check=False)

    return 0 if results and all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
