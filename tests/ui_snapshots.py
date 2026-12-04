#!/usr/bin/env python3
"""Run the UI tests on the iPhone Duo simulator in each orientation and appearance.

The UI tests run in the orientation and appearance the simulator is in, and XCUIDevice cannot
rotate the iPhone Duo simulator. This script sets each combination, fixes the status bar at 9:41
so screenshots do not depend on the clock or battery, runs the tests and restores the simulator.

    python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE"
    python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --orientation portrait --appearance dark
    python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --only AppScreenSnapshotTests

A missing reference image is recorded and fails its test once; run again to compare. Exit status
is 0 when every combination passes and 1 otherwise. Result bundles are left in --output.
"""
import argparse
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
ORIENTATIONS = {"portrait": "portrait", "landscape": "landscape-left"}


def run(*command, check=True):
    return subprocess.run(command, check=check, capture_output=True, text=True)


def current_appearance(device):
    return run("xcrun", "simctl", "ui", device, "appearance").stdout.strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--device", required=True, help="Booted iPhone Duo simulator UDID")
    parser.add_argument("--orientation", choices=[*ORIENTATIONS, "both"], default="both")
    parser.add_argument("--appearance", choices=["light", "dark", "both"], default="both")
    parser.add_argument("--only", help="Test class or test, for -only-testing:SidebarChatAppUITests/<value>")
    parser.add_argument("--output", type=Path, default=Path("/tmp/sidebar-chat-ui-tests"))
    args = parser.parse_args()

    orientations = list(ORIENTATIONS) if args.orientation == "both" else [args.orientation]
    appearances = ["light", "dark"] if args.appearance == "both" else [args.appearance]
    args.output.mkdir(parents=True, exist_ok=True)
    original_appearance = current_appearance(args.device)
    build = ["xcodebuild", "-project", str(ROOT / "SidebarChatApp.xcodeproj"), "-scheme", "SidebarChatApp",
             "-destination", f"id={args.device}", "-derivedDataPath", str(ROOT / "DerivedData")]
    only = ["-only-testing:SidebarChatAppUITests" + (f"/{args.only}" if args.only else "")]
    results = {}
    try:
        subprocess.run([*build, "build-for-testing", "-quiet"], check=True)
        run("xcrun", "simctl", "status_bar", args.device, "override", "--time", "9:41",
            "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
            "--batteryState", "charged", "--batteryLevel", "100")
        for appearance in appearances:
            run("xcrun", "simctl", "ui", args.device, "appearance", appearance)
            for orientation in orientations:
                run("sim-use", "ios", "rotate", ORIENTATIONS[orientation], "--device", args.device)
                bundle = args.output / f"{orientation}-{appearance}.xcresult"
                subprocess.run(["rm", "-rf", str(bundle)], check=True)
                test = subprocess.run([*build, "test-without-building", *only, "-resultBundlePath", str(bundle)],
                                      capture_output=True, text=True)
                lines = [line for line in test.stdout.splitlines()
                         if " error: " in line or "' failed (" in line]
                results[(orientation, appearance)] = test.returncode == 0
                status = "pass" if test.returncode == 0 else "FAIL"
                print(f"{orientation:9s} {appearance:5s} {status}  {bundle}", flush=True)
                for line in lines:
                    print("    " + line.split(": error: ")[-1][:240], flush=True)
    finally:
        run("xcrun", "simctl", "status_bar", args.device, "clear", check=False)
        run("xcrun", "simctl", "ui", args.device, "appearance", original_appearance, check=False)
        run("sim-use", "ios", "rotate", "landscape-left", "--device", args.device, check=False)
    sys.exit(0 if results and all(results.values()) else 1)


if __name__ == "__main__":
    main()
