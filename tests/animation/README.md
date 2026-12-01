# Animation Testing scenarios

SidebarChatApp is the first app verified with
[Animation Testing](https://github.com/zunda-pixel/swift-animation-testing). The app links the
`AnimationTesting` library from a sibling checkout (`../swift-animation-testing`). The app never
uses UIKit private API for this; the probe reads public presentation layers and app-owned events.

## How it works

`SidebarChatApp/AnimationTestingSupport.swift` runs a scenario when the app is launched with
`ANIMATION_TESTING_SCENARIO`. It selects the Chat tab, waits 1.5 s, measures Slow Animations,
starts the probe, shows a magenta sync marker, performs the scenario's steps in-process, waits for
the end condition, shows a second marker and writes `tmp/AnimationTesting/<scenario>.json` and
`<scenario>.suite.json` in the app container. Without the variable nothing runs.

The open animation is a `UIViewPropertyAnimator` started through
`AppInstrumentation.animators`. With no scenario driver the hub starts it unchanged; the scrub and
reverse scenarios claim the same production animator.

Instrumented work: `transition.open` and `transition.sidebar` animation intervals, `message.size`
for each message measurement with its full input, `list.row.configure` and `list.row.selection`.

| Scenario | Steps | Main checks |
| --- | --- | --- |
| `open-conversation` | Select Alex Morgan | Title envelope, no vertical message jumps, visibility, overlap, sizing repeats, work and motion after the open, main-thread intervals, duration |
| `open-then-close` | Select, then deselect 120 ms later | Final closed state stable for 0.8 s, no work after the sidebar settles |
| `switch-during-open` | Select Alex Morgan, then Jamie Chen 120 ms later | Final state on Jamie Chen |
| `rotate-during-open` | Select, then request portrait 120 ms later | Conversation kept in the compact stack |
| `type-draft` | Open, then type 10 characters | No list row updates or message sizing while typing |
| `open-scrub`, `open-scrub-curved` | Pause the open animator and hold fractions 0, 0.25, 0.5, 0.75 and 1 | Display after each `fractionComplete` change, animator states, completion position |
| `open-reverse` | Start, reverse after 120 ms, resume forward 80 ms later | Animator states, completion at the end, final state |

## Run

```sh
swift build --package-path ../swift-animation-testing
export SIM_USE_DEVICE='<booted iPhone Duo simulator UUID>'
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=$SIM_USE_DEVICE" -derivedDataPath DerivedData build
xcrun simctl install "$SIM_USE_DEVICE" DerivedData/Build/Products/Debug-iphonesimulator/SidebarChatApp.app
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario open-conversation --runs 20 --output /tmp/animation/open
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario open-conversation --record --output /tmp/animation/open-video
python3 tests/animation/metrics.py /tmp/animation/open
```

Use the inner display in landscape with the sidebar hidden, as in the verification skill. Each run
leaves `trace.json`, `suite.json`, `report.json`, `report.txt` and, with `--record`,
`recording.mp4` aligned to the trace. The script exits 0 when all runs pass, 1 on any failure
and 2 on inconclusive results.

### Experimental defects

Defects compile only with an extra condition and never in the normal build:

```sh
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=$SIM_USE_DEVICE" -derivedDataPath DerivedData-defects \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) ANIMATION_TESTING_DEFECTS' build
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario open-conversation --defect title-lag --runs 5
```

| Defect | Change | Scenario |
| --- | --- | --- |
| `title-lag` | Aligns the title with the pane position from two frames earlier | `open-conversation` |
| `message-jump` | Shifts message layers 24 pt down for 50 ms during the slide | `open-conversation` |
| `duplicate-sizing` | Invalidates and lays out the messages again after the open | `open-conversation` |
| `main-thread-delay` | Blocks the main thread for 120 ms during the slide | `open-conversation` |
| `stale-completion` | Reselects the conversation from the open animator's completion | `open-then-close` |

## Results

Measured on 2026-12-01: iPhone Duo simulator (iOS 27.3), inner display in landscape, Debug build,
light appearance, default text size, Slow Animations disabled (measured speed about 0.98), host
macOS 27.2.1 with Xcode 27.3. These are simulator functional results, not performance baselines.

### Normal runs

| Scenario | Runs | Required checks |
| --- | --- | --- |
| `open-conversation` | 20 | 20 pass |
| `open-then-close` | 20 | 20 pass |
| `switch-during-open` | 20 | 20 pass |
| `open-scrub`, `open-scrub-curved`, `open-reverse` | 5 each | 5 pass each |
| `type-draft` | 5 | 5 pass |
| `rotate-during-open` | 1 | inconclusive: the sim-use rotation landed about 1.7 s after the step, after the 0.3 s open ended |

Metric ranges in the 20 `open-conversation` runs, used for the thresholds in
`AnimationThresholds`: title minus divider −6.4 to +37.7 pt; vertical message motion 0 pt;
longest display-link interval inside the open 17–28 ms; open 367–389 ms; 28 message
measurements with no repeats; title motion after the open 9.1–10.2 pt.

### Experimental defects (5 runs each)

| Defect | Detected | By |
| --- | --- | --- |
| `title-lag` | 5 of 5 | `title-within-baseline-envelope` (up to 108 pt from the divider) |
| `message-jump` | 5 of 5 | `messages-no-vertical-jump` (24 pt steps) |
| `duplicate-sizing` | 5 of 5 | `sizing-no-repeats` (28 repeated inputs) |
| `main-thread-delay` | 5 of 5 | `main-thread-during-open` (about 150 ms interval); the title envelope also failed in 2 runs |
| `stale-completion` | 5 of 5 | `closed-state` (conversation reselected after closing) |

These counts are the provisional acceptance target from the task (0 false detections in 20 normal
runs, 5 of 5 per defect). They are not an accuracy guarantee.

### Findings in the current app

- The detail title does not stay at a fixed distance from the pane during the open. Relative to
  the divider it moves from about −6 to +37 pt around its settled +20 pt, jumps about 12 pt when
  the open ends, and drifts back over about 300 ms. A 60 fps recording aligned with the trace
  showed the same positions within about 1 pt. The optional checks `title-follows-pane` and
  `title-still-after-open` report this in every run; the required envelope check guards against
  regressions beyond it.
- With a paused or reversed animator the title does not follow the panes, because UIKit animates
  the navigation title separately. During a reversal, presentation and the recording disagreed for
  the title, so geometry inside a reversal is presentation-only.
- Selecting a conversation blocks the main thread for about 200 ms before the open starts in the
  Debug simulator build. This is main-thread time, not a measured display hitch.
- Replacing the open's `UIView.animate` with `UIViewPropertyAnimator` and `startAnimation()` added a
  layout pass at an intermediate width (140 measurements, 84 repeats, +46 ms). The app uses
  `runningPropertyAnimator` with the original options, which matched the original.

### Not verified here

- Performance on a physical device in Release, `XCTHitchMetric` and hitch tables: no iPhone was
  connected. The performance suite marks its checks as unsupported on the simulator.
- Slow Animations: the Simulator setting could not be enabled without the menu, so the calibration
  was only observed at normal speed.
- Rotation during the open: the host rotation arrives too late at normal speed.
- The host runs macOS 27.2.1, below the package's macOS 27.3 minimum. The host tools built with a
  27.3 deployment target ran here, but this is not a supported configuration.
