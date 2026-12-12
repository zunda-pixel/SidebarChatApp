# Animation Testing scenarios

SidebarChatApp is the first app verified with
[Animation Testing](https://github.com/zunda-pixel/swift-animation-testing). The app links the
`AnimationTesting` library pinned to its published tag, 0.2.0. `run.py` drives the
`animation-testing` command-line tool from a sibling checkout of the same tag
(`../swift-animation-testing`). The app never
uses UIKit private API for this; the probe reads public presentation layers and app-owned events.

## How it works

`SidebarChatApp/AnimationTestingSupport.swift` runs a scenario when the app is launched with
`ANIMATION_TESTING_SCENARIO`. It selects the Chat tab, hides the sidebar, waits 1.5 s, measures Slow Animations,
starts the probe, shows a magenta sync marker, performs the scenario's steps in-process, waits for
the end condition, shows a second marker and writes `tmp/AnimationTesting/<scenario>.json` and
`<scenario>.suite.json` in the app container. Without the variable nothing runs.
Scenario steps live in `AnimationScenario.swift`, with suite dispatch and shared checks in
`AnimationScenario+Checks.swift`. The other `AnimationScenario+*Checks.swift` files group the
checks by interaction (opening, animator control, sidebar, expansion, history, contact and composer).
Thresholds live in `AnimationThresholds.swift` and experimental defects in `ExperimentalDefects.swift`.

The open animation is a `UIViewPropertyAnimator` started through
`AppInstrumentation.animators`. With no scenario driver the hub starts it unchanged; the scrub and
reverse scenarios claim the same production animator.

Instrumented work: `transition.open`, `transition.sidebar` and `transition.detailSize` animation
intervals, `message.size` for each message measurement with its full input, `message.send`,
`list.row.configure` and `list.row.selection`. Tracked elements: the list, divider, both titles,
the detail pane, the composer, Select and every visible bubble.

| Scenario | Steps | Main checks |
| --- | --- | --- |
| `open-conversation` | Select Alex Morgan | Title envelope, no vertical message jumps, visibility, overlap, sizing repeats, work and motion after the open, main-thread intervals, duration |
| `open-then-close` | Select, then deselect 120 ms later | Final closed state stable for 0.8 s, no work after the sidebar settles |
| `switch-during-open` | Select Alex Morgan, then Jamie Chen 120 ms later | Final state on Jamie Chen, stable title position and size during restoration to the navigation bar |
| `rotate-during-open` | Select, then request portrait 120 ms later | Conversation kept in the compact stack |
| `type-draft` | Open, then type 10 characters | No list row updates or message sizing while typing |
| `open-scrub`, `open-scrub-curved` | Pause the open animator and hold fractions 0, 0.25, 0.5, 0.75 and 1 | Display after each `fractionComplete` change, animator states, completion position |
| `open-reverse` | Start, reverse after 120 ms, resume forward 80 ms later | Animator states, completion at the end, final state |
| `close-then-reopen` | Open, deselect at 1.5 s, select again at 3 s with the tiled sidebar visible | Closed and reopened states, no vertical message jumps in either direction, list title visible, no overlap, sizing count, nothing moving after the reopen |
| `reselect-during-close` | Open, deselect at 1.5 s, select Jamie Chen 120 ms later | Final state on Jamie Chen, no vertical jumps while the sidebar reverses, messages inside the window, sizing count |
| `expand-restore` | Open, expand at 1.5 s, restore at 3 s | Expanded and restored states, title and messages visible and inside the window, rows and bubble heights change without a step from before each resize until it settles, resizing text never taller than its bubble and always 14 pt inside its side edges, no overlap, sizing count |
| `expand-restore-at-oldest` | Open, scroll to the oldest message at 1 s, expand at 1.5 s, restore at 3 s | The oldest message stays 39.7 pt below the title before, during and after the resize; the long third message, a middle row and a row above the composer move without a step; resizing text stays inside its bubble |
| `expand-restore-in-history` | Open, scroll back so message 21 is just above the composer at 1 s, expand at 1.5 s, restore at 3 s | Message 21 stays 10 pt below the composer's top edge before, during and after the resize; resizing text stays inside its bubble |
| `expand-reverse` | Open, expand at 1.5 s, restore 120 ms later | Restored state, no vertical jumps, messages inside the window, sizing count |
| `contact-title`, `contact-title-expanded` | Open Alex Morgan, optionally expand, open the contact and close it with the same title action | Contact opens/closes, title alignment finishes, title stays 20 pt from the pane at y=24 with content 6 pt inside the capsule, within 0.15 pt through the slide’s end and native-host restoration |
| `send-message` | Open, type a draft, send | One more message, bubbles rise without jumps, composer stays put, no overlap when settled, sizing count |

## Run

```sh
git clone --branch 0.2.0 https://github.com/zunda-pixel/swift-animation-testing ../swift-animation-testing
swift build --package-path ../swift-animation-testing
export SIM_USE_DEVICE='<booted iPhone Duo simulator UUID>'
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=$SIM_USE_DEVICE" -derivedDataPath DerivedData build
xcrun simctl install "$SIM_USE_DEVICE" DerivedData/Build/Products/Debug-iphonesimulator/SidebarChatApp.app
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario open-conversation --runs 20 --output /tmp/animation/open
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario open-conversation --record --output /tmp/animation/open-video
python3 tests/animation/metrics.py /tmp/animation/open
```

For first-open latency, compare `selectionToCallbackMs` across repeated launches of each
build on the same simulator, alternating builds to limit drift. This measures from the
selection step to the next display-link callback in the separate cadence trace. It
excludes the preceding frame and does not measure pixel presentation. A missing cadence
trace yields no latency sample. Check the sample count alongside the original pass criteria.

Use the inner display in landscape, as in the verification skill. The app hides the sidebar
itself before a scenario, because choosing Chat leaves it open. Each run
leaves `trace.json`, `suite.json`, `report.json`, `report.txt` and, with `--record`,
`recording.mp4` aligned to the trace. The script exits 0 when all runs pass, 1 on any failure
and 2 on inconclusive results.

### Slow Animations

Slow Animations can be switched without the Simulator's menu:

```sh
xcrun simctl spawn "$SIM_USE_DEVICE" notifyutil -s com.apple.UIKit.SimulatorSlowMotionAnimationState 1
xcrun simctl spawn "$SIM_USE_DEVICE" notifyutil -p com.apple.UIKit.SimulatorSlowMotionAnimationState
```

Set the state back to 0 and post again afterwards. With Slow Animations enabled, pass `--time-scale 10 --expect-slow-animations enabled`. The app waits ten times longer
before the scenario and between its steps, and the script waits ten times longer for the trace.
Checks with fixed offsets after an event still use real time: `open-duration` reports unsupported
and `send-message` judges its settled windows too early. Geometry checks of the other scenarios
apply unchanged.

### Rotation during a normal-speed open

If the host rotation lands after the open, the run is inconclusive. Measure the time
between the `request host rotation to portrait` step and the first portrait state
in that simulator's trace. Pass the measured seconds to the next run, for example

```sh
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario rotate-during-open \
  --rotation-latency 1.05 --expect-slow-animations disabled --record --output /tmp/rotate-normal
```

The simulator can start its command before selection, targeting the same interruption
120 ms into the opening. Both executed steps remain in the trace. The required event
order is unchanged. The first portrait sample must occur between the two open events.
A later portrait sample cannot establish the overlap if the first one was too early.
Omit the option for the original schedule and for Slow Animations.

### Recording synchronization across rotation

`run.py --record` uses `video_sync.py` to align the video. A failed alignment makes
the run inconclusive unless a required functional check already failed. `sync.txt`
contains the reason.

The published CLI uses one marker rectangle and the trace's final window size.
During rotation, start and end markers have different window sizes. The wrapper
passes a temporary projection for each marker to the same CLI, then combines the
clock offsets and their error bounds. The original frames, events, marker records
and environment are preserved. `sync-markers.json` keeps the separate alignments.
The app's AnimationTesting dependency remains pinned to its published tag.

Run the regression checks with:

```sh
python3 -m unittest discover -s tests/animation -p 'test_video_sync.py'
```

The recovered slow-rotation recording from the handoff matches all four marker
transitions with offset −19.156737 seconds and error bound 86.3 ms. The larger bound
includes the difference between the start and end alignments. Frame-to-trace
comparisons must allow that uncertainty.

A fresh `open-conversation --record` run passed with four matched edges and a
35.7 ms bound. A fresh slow `rotate-during-open --record --time-scale 10` run also
passed with four matched edges and a 59.2 ms bound. Its original geometry and
events were retained. Unit tests also verify that a missing end marker leaves
the trace unchanged and makes a recorded run inconclusive.

Warming the sim-use daemon did not make normal-speed rotation overlap the open:
three further runs were inconclusive, with portrait arriving at 1.624 to 1.823 s
after opens ending at 0.825 to 0.859 s. Their 1-minute host load ranged from
18.59 down to 13.50. Keep the event-sequence precondition; these runs do not verify
rotation during the normal-speed open. Evidence is in `/tmp/sidebar-followup`.

### Comparing two builds while refactoring

`characterize.py` compares the traces of two builds. Record every scenario with the build to keep,
change the code, record again and compare:

```sh
for scenario in open-conversation open-then-close switch-during-open type-draft open-scrub open-reverse \
    close-then-reopen reselect-during-close expand-restore expand-reverse send-message; do
  python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario $scenario --runs 6 --output /tmp/animation/before/$scenario
done
# Change the code, build, install, then record to /tmp/animation/after with --runs 3.
python3 tests/animation/characterize.py /tmp/animation/before /tmp/animation/after
```

The baseline runs give the accepted range of each value. A candidate run differs when an event
count, the sequence of app states or the set of visible elements changes, when a settled element
frame, read just before each step that follows a settled state and at the end, moves by more than 0.5 pt, when the extremes of an element's position or size during the run
move by more than 4 pt (one sample at each extreme is set aside; the suites judge single-frame jumps), or when a transition's duration moves by more than 60 ms. Extremes and
durations that vary between baseline runs, such as how far an interrupted transition gets, are
given that much more room. It exits 1 on any difference. The suites judge fixed rules; this comparison catches changes the rules do not name, so
use both. Record both sides on the same simulator, appearance and text size.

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
| `main-thread-delay` | 5 of 5 | `main-thread-during-open` (about 150 ms interval). The stall leaves 125–153 ms unsampled; geometry checks fail when the sampled frames already break their limits (the title envelope in 3 of 5 runs) and are otherwise inconclusive |
| `stale-completion` | 5 of 5 | `closed-state` (conversation reselected after closing) |

Re-run on 2026-12-02 after geometry checks started treating unsampled intervals as missing
evidence (Codex review of the library): the same counts held, 60 of 60 normal runs passing and
5 of 5 detections per defect. The delay from the open's start to its first sample is 58–84 ms in
the Debug simulator and 31–35 ms on device, from the selection work, so open windows allow a
100 ms leading delay (`AnimationThresholds.leadingSampleDelay`) while interior gaps keep 50 ms.

These counts are the provisional acceptance target from the task (0 false detections in 20 normal
runs, 5 of 5 per defect). They are not an accuracy guarantee.

### Historical findings before the ordinary-open title fix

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

### Close, resize and send scenarios

Measured on 2026-12-03 on the same simulator setup (iOS 27.3, Debug, light, text size L), 6 runs
each before a refactoring and 2 to 6 after it: `close-then-reopen`, `reselect-during-close`,
`expand-restore`, `expand-reverse` and `send-message` passed every required check, and
`characterize.py` found no difference between the two builds in any of the 11 compared scenarios.
Message measurements were the same in every run: 252 for `close-then-reopen` and
`reselect-during-close`, 168 for `expand-restore`, 112 for `expand-reverse` and 57 for
`send-message`.

Findings in the current app, reported by optional checks:

- Fixed after these runs: when an expansion ended, bubbles that fit on fewer lines at the wider
  width shrank in one step and the rows above them moved 22 pt; restoring reserved the taller rows
  in one step before it started. The rows now take their new heights inside the resize animation.
  Verified on 2026-12-03 at normal speed: `expand-restore` and `expand-reverse` passed 6 of 6
  runs and the other ten scenarios 3 of 3. `characterize.py` against the traces from before the
  fix differs only in `expand-reverse`, where the rows now move during the interrupted expansion
  (lowest two-line bubble height 46–47 pt instead of 60 pt) and the rows are measured 168 times
  instead of 112, because a resize now measures them for the new width when it starts. With Slow
  Animations enabled and `--time-scale 10` (measured speed 0.10), `expand-restore` passed 3 of 3
  runs. A 60 fps recording at each speed shows the bubble and the rows above it moving through
  the whole resize.
- Fixed after that: with the rows resizing, a two-line message stayed wrapped until its bubble
  reached the final width, so for the last five to eight frames the bubble was up to 4 pt shorter
  than the two lines and clipped about 2 pt at the top and bottom. `text-fits-its-bubble` counts
  the frames in which the resizing text is taller than its bubble: 9 in each `expand-restore` run
  before the fix, 0 after it in 6 of 6 runs of `expand-restore` and `expand-reverse`. Resizing
  text now borrows up to 16 pt from the side margins when the bubble is within that distance of
  its final width, so it takes its final wrapping earlier. In the recording the sample message
  becomes one line about two thirds of the way through the expansion. A message whose last line
  break disappears in the final fifth of a resize wider than about 90 pt could still exceed its
  bubble; the sample conversation has none.
- Fixed on 2026-12-03: scrolled to the oldest message, expanding and then restoring left the list
  44 pt further up, with the first message under the title. The position was kept relative to a
  row near the composer, and the rows above it grew back after the expansion had already stopped
  at the oldest end. The list now stays at the oldest end while it is there.
  `expand-restore-at-oldest` reproduced the shift (the oldest bubble at y 98, 98 and 54 pt) and
  passed 4 of 4 runs after the fix.
- That scenario's long messages widen by about 170 pt and fit on one line only at the end, the case
  the 16 pt borrowing does not cover: the text was 1.9 pt taller than its bubble for two to three
  frames. Such text now keeps its last line inside and overflows at the top, where a line has
  about 3 pt above its letters, and `message.text.clipped` is recorded only beyond that room.
- With the list held at the oldest message, the row under the composer at the bottom edge starts
  44 pt lower when the resize begins and travels 88 pt instead of 44, and the next row enters from
  108 pt below. About 12 pt of that row is on screen. The optional `no-vertical-jump-message.*`
  check reports it in every run; it was the same before the fix.
- Fixed on 2026-12-03, replacing the 16 pt borrowing above: while resizing, the text of a
  bubble that changed its line count moved to 6 pt from the bubble's side edges instead of 14 pt.
  `text-leading-padding` and `text-trailing-padding` reproduced it in 33 of 186 frames. The
  bubble's background and resizing text are now laid out on every frame with the settled 14 pt
  margins. The bubble's width changes in the half of the resize where the bubble is taller,
  first when it gets shorter and last when it gets taller, so the text has room for its lines
  when they change: the sample message goes from 342 to 380 pt while its height is 60 to 49 pt,
  then becomes one line. The background sits in a zero-width view on the bubble's fixed side, so
  an outgoing bubble's right edge stays at the pane's edge. `expand-restore`, `expand-reverse`
  and `expand-restore-at-oldest` passed 5 of 5 runs and the other ten scenarios 2 of 2.
  Tracked elements now include each visible bubble's text as `text.<index>`.
- Slow Animations, measured on 2026-12-03 after the padding fix with `--time-scale 10` (measured
  speed 0.10): `expand-restore` passed 3 of 3 runs, `expand-reverse` 2 of 2 and
  `expand-restore-at-oldest` 2 of 2 for required checks. `open-then-close`, `switch-during-open`,
  `reselect-during-close`, `type-draft` and `open-reverse` passed their one run. `open-conversation`
  and `open-scrub` failed only the optional checks listed above, and `open-duration` is
  unsupported there. `send-message` judges its settled windows too early, as described under Slow
  Animations. `close-then-reopen` failed `messages-no-vertical-jump-reopening` in 1 of 2 runs: the
  first sample of the reopen read every bubble at the top of the list, 149 ms before the next
  sample. The other run was recorded and its bubbles enter on their rows, so this is the sampling
  artifact of freshly placed cells, which the leading gap hides at normal speed.
- Portrait with bottom tabs, checked on 2026-12-03 after the padding fix: `tests/verify.py` with
  `--portrait-tab-bar`, `--message-menu`, `--portrait-quick-switch`, `--portrait-swipe-back`,
  `--conversation-row-menu` and `--chat-inputs` all pass. Rotate to portrait before each one; the
  tab bar journey ends in landscape.
- Half-open hinge, checked on 2026-12-03: `tests/verify.py --folded-detail` passed on the build from
  before this session's changes but failed on `main` after the bubble padding fix, at
  `expanded-scroll-anchor`. Scrolled back in history, expanding moved the row being read 25 to
  31 pt up, because the rows are laid out more than once on the way to the new width and only
  the first pass kept the reading position. `expand-restore-in-history` reproduced it (the read
  row went from −10 to −35.7 pt below the composer's top edge). The position is now kept on every
  layout pass of a resize and applied once more when it ends. After the fix the scenario held the
  row within 0.33 pt in 3 of 3 runs, `--folded-detail` passed twice with a recording, and the
  other twelve scenarios, the landscape journey and the resize video check passed.
- Re-run on 2026-12-03 after the reading position fix: the six portrait journeys pass, and with
  Slow Animations and `--time-scale 10` `expand-restore-in-history`, `expand-restore`,
  `expand-reverse` and `expand-restore-at-oldest` passed 2 of 2 runs for required checks.
- The half-open hinge recording from `--folded-detail` was reviewed at 1 and 10 frames per second.
  Each fold shows the system's blurred snapshot, and on folding the expanded conversation a dark
  gradient over the left half, for about 0.6 s before the new layout appears; both come from the
  system's posture change, not the app. After folding the split view, the messages settle about
  18 pt lower over 0.3 s, within the journey's 24 pt tolerance and the same as on the build from
  before this session's changes (19 pt). Folding the expanded conversation keeps the messages in
  place.
- While a conversation closes, the detail pane leaves faster than the list's trailing edge. The
  gap between the divider and the first bubble column grows from 20 pt to about 104 pt as the
  divider fades, and the title moves 16–27 pt from the pane's leading edge around its settled
  20 pt.
- Closing measures all 28 messages six more times at a width of 567 pt before the sidebar moves
  (168 repeated inputs, 50–75 ms). Deselecting leaves 116–164 ms without a sample, and deselecting
  then selecting another row 120 ms later leaves 314–333 ms.
- The first sample of a reopen with the tiled sidebar visible reads the detail title far to the
  right of the window (x about 1774 pt) before it enters with the pane. It is offscreen there.

### Handoff verification on 2026-12-04

Rebuilt and installed app commit `377ca1f` on iPhone Duo 2, iOS 27.3, Debug,
inner display in landscape, light appearance and default text size L.
Ran every scenario three times at normal speed after the 1-minute host load stayed
below 12 for three consecutive 20-second observations. Simulator boot briefly raised
that load to 118 before these measurements. Each run records all three load averages
before and after execution in `host-load.json`.

The table reports required checks. Load is the range of the 1-minute host load at
those observations. The 5-minute and 15-minute averages still included simulator boot.

| Scenario | Pass | Fail | Inconclusive | 1-minute host load |
| --- | --- | --- | --- | --- |
| `close-then-reopen` | 3 | 0 | 0 | 8.36 to 9.70 |
| `expand-restore` | 3 | 0 | 0 | 9.06 to 10.88 |
| `expand-restore-at-oldest` | 3 | 0 | 0 | 10.85 to 12.69 |
| `expand-restore-in-history` | 3 | 0 | 0 | 9.46 to 10.85 |
| `expand-reverse` | 3 | 0 | 0 | 8.67 to 14.36 |
| `open-conversation` | 3 | 0 | 0 | 10.89 to 12.56 |
| `open-reverse` | 3 | 0 | 0 | 8.32 to 8.70 |
| `open-scrub` | 3 | 0 | 0 | 8.70 to 9.45 |
| `open-scrub-curved` | 3 | 0 | 0 | 9.45 to 9.71 |
| `open-then-close` | 3 | 0 | 0 | 9.91 to 11.05 |
| `reselect-during-close` | 3 | 0 | 0 | 9.44 to 10.75 |
| `rotate-during-open` | 0 | 0 | 3 | 9.00 to 9.82 |
| `send-message` | 3 | 0 | 0 | 8.99 to 9.46 |
| `switch-during-open` | 3 | 0 | 0 | 9.00 to 10.19 |
| `type-draft` | 3 | 0 | 0 | 9.48 to 9.98 |

All 45 traces started with the sidebar hidden and the list at x=0, width=867 pt.
Slow Animations calibration ranged from 0.986 to 1.000. The new 1.5-second launch
wait was sufficient in these runs. No required check failed. The sampling-gap
inconclusives reported under the previous host load of 57 to 140 did not recur.
This supports host load as the cause of those missing samples; it does not prove
that sampling will remain complete under other conditions.

`rotate-during-open` was inconclusive in all three normal-speed runs. Portrait state
arrived at 1.877 to 2.614 seconds, after the open ended at 0.828 to 0.858 seconds.
The required event sequence therefore did not occur. An additional run with Slow
Animations and `--time-scale 10` passed: portrait arrived at 3.353 seconds, before
the open ended at 3.739 seconds. Measured speed was 0.100 and 1-minute load was
9.91 to 11.40. The additional recording's sync-marker matching failed across the
orientation change, so it is not evidence of precise frame-to-trace alignment.

Optional findings remain: title tracking and post-open motion in `open-conversation`,
title envelopes in scrub and reverse, immediate display after scrub steps, repeated
sizing during reopen, and the bottom row's motion at the oldest end. Each occurs
in all three runs of its scenario. The optional main-thread selection check has too
few samples in all three `open-conversation` runs. These are excluded from the
required-check counts above.

Evidence remains locally under `/tmp/sidebar-handoff/animation`, with console and
host-load logs in `/tmp/sidebar-handoff/scenarios-duo2.log`. The additional slow
rotation run is under `/tmp/sidebar-handoff/rotate-slow`.

The selection-video audit reproduced a separate checker regression: the old 53 pt
row stride found no highlight for Avery Brooks. The checker now uses measured
87 pt preview rows and adds the 20 pt highlight inset to recover the list edge.
The default and explicit `--row 5` checks passed the full-resolution slow recording
with 74 title, 74 divider and 61 message frames. `--divider-entry --row 5` also
passed its 1,378 frames. The motion frames were visually reviewed. Half-scale
recordings erased the moving divider, so the selection procedure now records at
full resolution.

The interrupted recording also exposed avatar pixels being counted as sidebar
background. At 7.367 seconds the old scan reported width 253 px while the connected
sidebar background was only 178 px. Captured-image regression tests cover both
checker fixes. On a second recording at 1-minute load 9.18, `--interrupted --row 3`
recognized the partial sidebar and the correct row, then reported title spacing,
message position and width errors at 5.53 to 5.73 seconds, plus too few divider
frames. Those motion frames were reviewed, but those geometry assertions remain
unresolved. No application animation code was changed during this audit.

Duo 1's Slow Animations setting was restored to enabled. Duo 2 was left open in
landscape with its original normal animation speed. Duo 3 was not needed and was
left shut down. Physical-device verification remains manual: relaunch, choose Chat
with the tiled sidebar visible, select a conversation, and verify that the divider
moves along the list's trailing edge without crossing the selected row.

### Interrupted-video follow-up on 2026-12-04

The interrupted-selection errors above came from applying ordinary-open geometry
to a reversal. At 5.60 seconds the list edge was x=432 px, the incoming title x=468,
and its message x=479. The title-to-message gap was the settled 11 px. Cropping
the message from the list edge truncated its right side by 27 px and reported a
width change. The interrupted check now follows the message relative to the title.
The ordinary-open check keeps its list-relative title and message requirements.

The reversal also fades the divider out. The interrupted check requires its settled
line and checks any detectable moving line, but does not require a moving line
while it is faded. Captured-frame tests cover the independent trajectories and still
reject vertical message motion. Both saved interrupted recordings and three fresh
60 fps recordings pass. The fresh runs used 1-minute host loads of 10.73, 10.08 and
13.59; their motion frames were visually reviewed. The ordinary opening recording
still passes its 74 title, 74 divider and 61 message frames. All four captured-image
tests and `python3 tests/verify.py` pass. Evidence is under `/tmp/sidebar-followup`.

### Historical optional-check triage on 2026-12-04

| Finding | Decision and evidence |
| --- | --- |
| `title-follows-pane`, `title-still-after-open`, driven title envelope | Highest-priority app follow-up. A temporary `title.control` probe reproduced the open with the title label and its outer control tracked separately. During the moving interval, the applied correction differed from the current required correction by up to 26.41 pt, but matched the preceding sample's required correction within 0.17 pt. This identifies a one-frame rendering delay in the display-link correction. The ordinary-open video also reports title-spacing changes at 5.10 to 5.23 s, while the title-settle check passes 58 frames. The temporary probe was removed; the app correction has not been changed. |
| `no-vertical-jump-message.*` at the oldest end | Visual app follow-up. The trace reports a 44 pt step for message 11 near the composer. The oldest-message anchor and the explicitly tracked reading rows pass. Keep this finding open until a recording determines the visible portion affected. |
| `sizing-no-repeats` while reopening | Optimization follow-up. The baseline has 252 measurements including 168 repeated inputs, about 45 ms total in this Debug run. The required count and settled-work budgets pass. This trace alone does not establish a displayed hitch. |
| `scrub-display-immediate` | Diagnostic of pre-commit sampling. Immediate reads fail three of five steps, but after-flush and next-commit reads match all five. Judge visible scrub behavior with the required next-commit check. |
| `main-thread-during-selection` | Missing evidence. The short selection window has fewer than three samples. Do not treat the inconclusive optional result as a pass or as a measured hang. |

The title experiment and its recording are under `/tmp/sidebar-followup/title-experiment`.
The ordinary-open recording is under `/tmp/sidebar-followup/open-recorded`.
No thresholds were widened during this triage.

### Reusing message measurements on 2026-12-04

Closing and reopening previously measured the same 28 messages at the same width
several times: 252 measurements, including 168 duplicates. The controller now
reuses the result for an immutable message ID, cell width, bubble width limit,
trailing inset, resolved body font, display scale and layout direction. Font and
width changes get separate entries. When Send needs the source bubble geometry,
the sizing cell is configured for that message before its frame is read, even
when its measured size was cached.

`close-then-reopen` now requires zero duplicate inputs and at most 84 measurements.
Evaluating the captured pre-fix trace with this suite fails both checks. The
experimental `duplicate-sizing` defect discards cached measurements before its
forced layout so it still exercises repeated measurement.

Three normal-speed runs of `close-then-reopen` pass with 84 measurements and no
duplicates. Evidence for this change is under `/tmp/sidebar-render-fixes/cache-final`.
All fourteen non-rotation scenarios pass three required-check runs each (42 pass,
zero fail or inconclusive), at 1-minute host loads 5.93–8.11. The three normal-speed
rotation runs remain inconclusive because portrait arrives after the open ends;
their launch load was 8.92. Optional title and oldest-end findings remain open.
The recording-backed close/reopen and Send runs also pass; consecutive recorded
frames were reviewed. `--chat-inputs` passes, including multiline and consecutive
sends, and all 28 portrait/landscape, light/dark screen comparisons pass without
changing references. Source checks and the eight video-checker unit tests pass.

The Release app was built with the existing local development identity and installed
on the physical iPhone Duo. CoreDevice's installed-app query confirmed bundle
`com.example.SidebarChatApp`, version 1.0, build 1. Signing settings in the project
were preserved. Physical-device animation review remains manual.

### Physical device

Measured on 2026-12-02: iPhone Duo (iPhone19,4) on iOS 27.3, inner display in landscape, Release
build signed for development, thermal state nominal, charging, Auto-Lock off, text size XS (the
device's setting; the simulator used L). The display runs up to 120 Hz; the probe's display link
stayed at 60 Hz. Instruments showed about 120 surface swaps per second during the open, so
display-link callbacks are not displayed frames.

| Run | Runs | Result |
| --- | --- | --- |
| Performance, events only, after 3 warm-up runs | 20 | 20 pass. Open 331–353 ms (median 348 ms); longest callback interval inside the open 17–29 ms; 28 measurements, 10–15 ms total |
| Functional, geometry sampling | 20 | 20 pass for required checks. Title minus divider −8.8 to +38.6 pt, within the simulator-derived envelope by about 5 pt |
| Performance with Animation Hitches, after 1 warm-up run | 5 | 5 pass. No hitches inside the open; the selection hang overlaps its first 30–33 ms |
| Same with `main-thread-delay` (Release build with defects) | 5 | 5 detected by `main-thread-during-open` and `hangs-during-open` |

The Animation Hitches runs use `run.py --physical --xctrace --performance`. The script records
with xctrace, copies the trace from the app container with devicectl and imports the `hitches`
and `potential-hangs` tables with `animation-testing import-instruments`, aligned on the
`transition.open` signpost.

What the device recordings showed:

- The injected 120 ms main-thread block appeared as a 121 ms “Brief Unresponsiveness” hang
  0.10 s into the open in all 5 runs, at the injected time. Hitch tables showed no hitch inside
  the open in those runs; one earlier recording showed a single 8.33 ms hitch. Core Animation
  keeps the slide running in the render server, so a main-thread block mostly shows up as an
  unresponsive main thread rather than as dropped frames.
- Every run, with or without defects, had a “Potential Interaction Delay” of 73–80 ms starting
  about 45 ms before the open begins: the selection work. The probe's optional
  `main-thread-during-selection` check reports 72.5–79 ms callback intervals in 10 of 20
  functional runs, the same work seen from inside the app. Two of those stalls appear only
  as recorded callback gaps whose first callback was not stored as a sample; the check has
  counted them since the library began reading recorded gaps.
- Budget windows count work that overlaps them, so that hang contributes 30–33 ms to
  `hangs-during-open`. `hangTimeDuringOpen` is 80 ms: above those normal runs and below the
  152–156 ms that the `main-thread-delay` runs total. These numbers come from re-importing the
  saved recordings above with the current library.
- Hitches of 16.7–50 ms occurred 1.6–2.2 s before the open, during launch and the tab change.
  They are outside the checked window.
- `hitchTimeDuringOpen` is 0 because no normal run had a hitch inside the open (5 runs). That
  sample is small; widen it with more runs before relying on it in CI.

### Not verified here

- `XCTHitchMetric` in an XCTest performance test: the device hitch numbers come from Instruments
  through `import-instruments`. The UI test target added later covers menus, not hitches.
- Slow Animations: the Simulator setting could not be enabled without the menu, so the calibration
  was only observed at normal speed.
- Rotation during the open: the host rotation arrives too late at normal speed.
- The host runs macOS 27.2.1, below the package's macOS 27.3 minimum. The host tools built with a
  27.3 deployment target ran here, but this is not a supported configuration.

### Contact-title host restoration

Both contact scenarios also check `latest-message-keeps-composer-gap-opening`
and `-closing` through native-title restoration. The newest bubble's bottom
must stay 16 pt above the composer's top, within 1 pt. This rejects
the previously recorded expanded-contact regression: pane setup changed the
scroll offset before the reading position was captured, moving the newest bubble
about 14 pt downward. Capture the position before any pane geometry changes.
Review the full opening and closing recording, including the initial column swap,
with the composer and newest bubble visible together. The synchronous initial
column layout can leave a 300–400 ms gap in native probes. Do not widen the
sampling-gap limits to hide it: check **every original recorded frame** from
100 ms before opening through closing with the companion video check. It also
requires the recorded composer coordinates to remain stationary:

```sh
python3 tests/verify_contact_gap_video.py /tmp/contact-title-expanded-slow/run-01/recording.mp4 \
  --trace /tmp/contact-title-expanded-slow/run-01/trace.json \
  --output /tmp/contact-title-expanded-slow/run-01/gap.json
```

The checker uses the aligned recording markers from the adjacent `report.json`,
keeps original video timestamps and rejects more than 1 pt of bubble movement.
Use the inner display in landscape, default text size, light or dark appearance,
Alex's newest blue message visible, and the keyboard hidden. Check normal and Slow
Animations, split and expanded detail. Run `expand-restore`, `expand-reverse`,
`expand-restore-at-oldest` and `expand-restore-in-history` to preserve scroll anchors.

`contact-title` invokes the live title button's primary action. It tracks the
capsule and its content stack separately from the detail pane. Each required
window starts 50 ms before the actual `title.hostRestore` interval and ends 800 ms
after it. This captures the frame after reparenting and the native inset's remaining
motion without conflating it with earlier native column construction.
Contact requests are separated by two seconds, and
the trace continues for two seconds after closing, providing the required quiet
window after native springs and correction have finished. The final state also
requires the alignment driver to have stopped, so keeping the title under permanent
correction cannot pass. Keep the 50 ms sample-gap limit; a missing interval
is inconclusive. Review a complete normal and Slow Animations recording separately
for the beginning of the slide.

```sh
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario contact-title --runs 20 --output /tmp/contact-title-normal
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario contact-title-expanded --runs 20 --output /tmp/contact-title-expanded-normal
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario contact-title --time-scale 10 --expect-slow-animations enabled --record --output /tmp/contact-title-slow
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario contact-title-expanded --time-scale 10 --expect-slow-animations enabled --record --output /tmp/contact-title-expanded-slow
```

The same position checks reject the captured pre-fix trace: its horizontal coordinate
changes for one sample at each host restoration; top and internal content spacing
remain constant. Under Slow Animations, the previous speed-only stopping rule
also hands back while the native inset is still about 0.4 pt off target, causing a
small oscillation after the pane has already stopped. Require the native host and
the displayed title to agree within a quarter of a
physical pixel before handing control back; a low per-frame speed alone is not
settled under Slow Animations. Finish the restored host's layout inside the
disabled-actions transaction and flush it before normal UIKit ownership resumes.
No title frame, font, size or appearance is changed.

### Swift Testing integration corrections on 2026-12-08

The integration tests use Animation Testing 0.2.0's Swift Testing and XCUIHinge
adapters. A successful required-check report used to leave three ordinary-open
optional results unresolved: the title correction arrived one frame late, the
title could move after completion, and the selection window sometimes contained
only one or two display-link samples. The integration test now also requires each
optional result in its three recorded scenarios to pass. The scenario definitions,
required flags, event anchors, sample requirements and tolerances are unchanged;
`AnimationTestingSupport.swift` is byte-identical to the pre-fix version.

For an ordinary open with the sidebar hidden, the live title now follows the
pane's animation, using the existing committed-layout title alignment path, rather
than correcting the preceding frame from a display link. The initial host is
prepared before the first moving frame. Its restoration is named
`title.openHostRestore`; `title.hostRestore` remains exclusive to contact opening
and closing, so the existing contact check windows still identify those same two
handoffs. The UI test additionally checks that there are zero contact handoffs
in the ordinary-open scenario and exactly two in each contact scenario.

The outer Chat navigation controller and the detail navigation controller now
keep their bars local, as the list controller already does. This avoids automatic
bar-container promotion across the nested navigation controllers. Reapplying an
unchanged title no longer invalidates and fits it on every pane layout; name and
Dynamic Type changes still update its size. Instrumented selection and open
substeps retain the original transition anchors and make the setup work visible.

A five-iteration native Swift Testing run passed all 14 ordinary-open checks in
each iteration, including the three optional checks. The title-to-divider offset
was within 0.5 pt of the existing 20 pt target; the selection-window display-link
intervals were at most 20.5 ms against the unchanged 50 ms limit. This does not
establish that all app setup work takes less than one frame. Evidence:
`/tmp/sidebar-animation-root-repeat.xcresult` and its exported attachments in
`/tmp/sidebar-animation-root-repeat-attachments`.

XCUIHinge angle readback can precede the display switch and layout. The scoped
hinge test now waits for three consecutive observations of the requested cover,
half-open or open layout before checking the conversation, and waits for the
original full-open layout after restoration. The existing angle tolerance,
20-second timeout, title, hittable composer, newest-message and spacing assertions
remain in place. The half-open observation respects UIKit's reserved hinge band.

The full light/dark rerun in `/tmp/sidebar-animation-integration-complete`
retains an environmental timing failure rather than treating it as a pass.
During that run the 12-core host's load averages rose from 85 to over 500.
Light ordinary-open had a 541 ms callback gap, a 296.8 ms leading sample gap
and a 604.4 ms open; dark ordinary-open had only one selection-window sample.
Both contact scenarios and all three hinge postures passed in each appearance.
The unchanged evaluator correctly rejected the missing timing evidence. These
runs do not supersede the five successful native iterations, and those successful
iterations do not erase this failed rerun. No automatic retry, sample fabrication,
threshold increase or required-to-optional conversion was introduced.

The final full-screen matrix at `/tmp/sidebar-animation-screen-final` was stopped
before its first job completed as host load approached 1000 and even process
inspection stalled for over a minute. It is incomplete, not a passing matrix.
The final-source single existing landscape conversation snapshot passed in
`/tmp/sidebar-animation-local-root-snapshot`. All 40 reference-image hashes remain
unchanged. At the end of that attempt, the final-source 20-run matrix, normal/Slow
Animations recordings and related interrupted scenarios were still outstanding.
The resumption below records subsequent verification. The earlier pane-following candidate's 20 ordinary-open runs passed every check;
its recorded run also passed `verify_selection_video.py --settle` over 57 frames,
and its consecutive frames were visually reviewed. Those earlier results are
retained under `/tmp/sidebar-animation-open-20` and
`/tmp/sidebar-animation-pane-title-open`; they do not substitute for the remaining
final-source verification.


### Verification resumed after host recovery on 2026-12-08

A load check before boot reported 7.28, but booting the dedicated Duo 3 started
many simulator services and raised the one-minute host load to 174.15. The first
light integration run retained one inconclusive result: two selection-window
samples instead of the unchanged minimum of three. Its title and all required
checks passed. After startup work settled, the same source and unchanged suite
passed in dark and then light. Both reports contain all 14 ordinary-open checks
and all 10 checks for each contact scenario passing, including optional checks;
the hinge cases also passed. The light callback interval was at most 18.5 ms and
dark at most 23.7 ms against 50 ms, with three samples in each selection window.
The title-to-pane offset was within 0.5 pt of its 20 pt target.

Retain the boot-time failure at `/tmp/sidebar-animation-resume-integration`.
The successful light rerun is `/tmp/sidebar-animation-responsive-light`, with
host observations in `/tmp/sidebar-animation-responsive-light-host.txt`; the
successful dark run is in the original resume output. Check load after boot,
not just before it, and allow simulator startup work to settle before timing
measurements. No test delay, retry policy, tolerance or suite requirement was
changed to obtain these results.

The initial screen matrix caught a separate regression in the pushed Meeting
Place destination's bar ownership. Commit `463f512` restores automatic integration
for that destination in both its detail and outer Chat navigation containers,
then restores local conversation bars when returning. The existing dark image
comparison caught the regression; added position assertions also reproduced it
in light without changing snapshot precision. See the [UI test evidence](../../SidebarChatAppUITests/README.md).

The complete fixed-source screen matrix passed 32 comparisons with zero skipped
tests: 9 landscape and 7 portrait screens in each appearance, in
`/tmp/sidebar-animation-final-snapshots`. All 40 reference-image hashes are unchanged,
as are the image precision (0.99), perceptual precision (0.98) and crops. Output
images and consecutive frames of the detail push/pop recording were reviewed.

### Sidebar resize mistaken for rotation

The supplementary `reselect-during-close` run exposed another production failure
with the unchanged suite. Its second `transition.sidebar` begin was absent, so
three checks lacked their original window; the settled-window visibility and
quiescence checks also failed. Diagnostic events showed that UIKit did deliver
the hide callback. Chat had treated a width change from 951 to 671 pt as rotation,
although the window remained 951 × 669 pt and the coordinator's target transform
was identity. Its rotation filter discarded the callback, delaying pending
conversation presentation until the old opening completion.

Chat now reserves its rotation protection for nonidentity window rotation
transforms. Ordinary container resizing still calls UIKit and requests placement
reconciliation, while visibility callbacks remain available to reverse the panes.
`navigation.sizeChange` and `sidebar.visibilityCallback` retain the relevant
geometry and filtering state in the production trace. No synthetic transition
anchor or completion was introduced: the second original begin/end pair now
comes from the actual native callback. The unchanged nine checks passed on the
first recorded fixed run, with 84 message measurements instead of the failed
run's 112 and the same original budget.

Before-fix evidence: `/tmp/sidebar-animation-final-normal/reselect-during-close`,
`/tmp/sidebar-reselect-before-record`, and `/tmp/sidebar-reselect-diagnostic`.
The initial fixed recording and trace are in `/tmp/sidebar-reselect-fixed-record`.
The same scenario is now a fourth argument of the native Swift Testing integration
test, using its existing suite; the original three arguments, hinge cases, contact
handoff counts and optional-check assertions remain in place.

### Incoming title during sidebar reversal

A supplementary title-to-pane check keeps the original 20 ± 3 pt ordinary-open
criterion during the second native sidebar transition, using that transition’s
existing 250 ms leading-sampling allowance. It is a separate suite in
`tests/animation/reselect-title.suite.json`; the original nine-check scenario and
`AnimationTestingSupport.swift` are unchanged. Swift Testing evaluates both suites.
For a CLI trace, evaluate the supplemental check separately:

```sh
../swift-animation-testing/.build/debug/animation-testing evaluate \
  --trace /tmp/sidebar-animation-final-verified/reselect-during-close/run-01/trace.json \
  --suite tests/animation/reselect-title.suite.json --report-dir /tmp/reselect-title-report
```

The captured pre-fix trace at `/tmp/sidebar-reselect-fixed-record` fails this check
by up to 6.43 pt; the first corrected trace at `/tmp/sidebar-title-actual` passes
with a worst error of 0.32 pt. That first candidate still had a vertical-host
handoff problem, so it is not final verification evidence for other checks.

The final implementation follows the navigation item's current live title view,
rather than a retained outgoing native host. It fixes the title's bar-relative top
when reparenting, and composes every retained pane position/width spring when a
transition reverses. It restores the native parent and constraints on completion.
No new private API or local package override is used.

The pixel observer now finds the incoming title from the received bubble and its
avatar, excluding message text behind the transparent bar. During a reversal,
rightward title motion is compared with the pane's simultaneous rightward motion;
the original 3 px independent-motion limit remains. Title width (6 px), message
spacing (8 px), vertical motion (3 px) and ordinary-opening checks are unchanged.
Four captured current-title frames extend the existing fixtures. Tests reject a
clipped name, a 12 px independently shifted title, and the existing vertically
shifted message. This corrects the measurement target rather than accepting a
missing or displaced title.

For isolated compiler products without changing package versions, the UI runner
accepts `--derived-data /tmp/sidebar-animation-clean-build` and
`--cloned-source-packages "$PWD/DerivedData/SourcePackages"`. The latter disables
automatic package resolution and reuses the existing pinned checkouts. Always
require a successful build before installation and test execution. Failed raw
build experiments are retained in `/tmp/sidebar-title-*-build.log` and are not
accepted as verification evidence.

### Native UI sampling and XCTest system logging

The first final native UI run retained a genuine 73.0 ms sampling gap in light
and a 71.1 ms gap in dark, both near trace time 2.65 s during the reversal.
The original 50 ms maximum interior gap correctly made three original checks
and the supplemental title check inconclusive. All 20 ordinary CLI repetitions
stayed below 42 ms in that window; this was not a reason to relax the native check.
The failures remain in `/tmp/sidebar-final-native-14`.

A separate temporary native test and Time Profiler recording reproduced the
problem at 75.5 ms (`/tmp/sidebar-native-cadence.trace`). The main-thread stacks
at the missing interval were `XCTAnimationDidStop` →
`UIViewAnimationStateAccessibility.animationDidStop` →
`_UIAccessibilityBroadcastNotificationFunction` → `_os_activity_stream_reflect`,
including synchronous XPC logging and repeated dyld image lookups. The title
handoff itself took about 5 ms. Avoiding unchanged title commits did not resolve
the gap and that candidate was reverted. The test’s explicit result reads also
started after the gap, as confirmed by mapping the trace clock to the test log.

Only the native recorded-scenario application's launch now sets
`OS_ACTIVITY_MODE=disable`, and attaches that setting as
`measurement-environment.txt`. This removes system-log output from the measured
process; the AnimationTesting in-process event store, trace, suites, timestamps,
required/optional assertions and all numeric limits remain active. Snapshot and
hinge launches and the ordinary CLI/Instruments workflow retain their existing
logging configuration. In the isolated control, the original nine checks passed,
the maximum reversal sample interval was 16.67 ms, and every event-name/kind count
matched the failed trace (128 events). See
`/tmp/sidebar-cadence-without-system-log` and its exported attachments.

This is scoped measurement configuration for the current Xcode/runtime, not a
production logging change. The permanent, compile-flagged native positive control
`AnimationIntegrationTests/rejectsInjectedMainThreadStall()` verifies the original
50 ms callback check against the existing 120 ms defect with the same setting.
Its [build and run procedure](../../SidebarChatAppUITests/README.md#native-timing-without-system-log-reflection)
keeps it separate from normal builds.

### Final accepted evidence on 2026-12-08

All measurements use the published AnimationTesting 0.2.0 and UIKitCorePrivate
0.0.21 pins. `AnimationTestingSupport.swift` is byte-identical to the retained
pre-fix file (SHA-256 `9a56bbfd551f176b7809be999810da5b8cec5cda4abd793378622d45c2b61032`).

| Verification | Result | Evidence |
| --- | --- | --- |
| Native Swift Testing recorded scenarios and XCUIHinge postures, both appearances | 14 conditions passed, including every optional check | `/tmp/sidebar-final-native-stable` and `/tmp/sidebar-final-native-light-resume` |
| Ordinary open, contact, expanded contact and reversal | 20 runs each, all original checks passed; reversal also passed its supplemental title check | `/tmp/sidebar-animation-final-verified` |
| Final normal-build reversal | Another 20 original and 20 supplemental suites passed | `/tmp/sidebar-final-reselect-stable` |
| Open then close, switch during open and close then reopen | All original checks passed | `/tmp/sidebar-final-interrupted` |
| Normal and Slow recordings | Reviewed moving panes, intact title and bubbles, and native handoffs; normal/Slow reversal pixel checks passed | `/tmp/sidebar-title-y-smoke`, `/tmp/sidebar-final-slow` |
| Full screen snapshots | 32 passed, zero failures or skips | `/tmp/sidebar-final-screen-stable` |
| Message/row menu snapshots in both orientations and appearances | 8 passed, zero failures or skips | `/tmp/sidebar-final-menu-snapshots` |
| Five existing compile-only defects | Each detected 5/5 by its original targeted check | `/tmp/sidebar-final-defects` |
| Native real-stall control with system logging disabled | Passed; original callback checker rejected the injected delay, maximum 142 ms against 50 ms | `/tmp/sidebar-native-delay-control.xcresult` |

The normal repetition total is 100 runs: 1,040 original check results and 40
supplemental reversal-title results passed. All 40 reference PNG hashes, crop
regions and comparison precision (0.99 / 0.98) are unchanged. Exported images for
all four screen configurations and all eight menu captures were visually reviewed.
The native control also confirms the fault build and active defect in the trace.
The normal installed binary was restored and its SHA-256 compared with the clean
normal build after the control; Slow Animations was restored to zero.

The light full native attempt retained an inconclusive optional selection check
because only two samples landed in its original window. The explicit light
recorded-scenario rerun passed all four cases, including the same three-sample
minimum; the dark full run and both sets of three hinge cases passed. The failed
attempt remains in `/tmp/sidebar-final-native-stable`. No automatic test retries,
artificial samples, longer check windows or tolerance changes were introduced.

Two ordinary-speed host rotation attempts arrived after the open had ended, so
their original overlap precondition remains inconclusive in
`/tmp/sidebar-animation-verified-normal/rotate-during-open` and
`/tmp/sidebar-rotate-responsive`. The final Slow rotation recording satisfied that
same precondition and passed, with all four video markers aligned using their own
window orientation. The Slow ordinary-open duration check remains unsupported by
its original requirement that Slow Animations be disabled; its other 13 checks
passed. These records were preserved rather than reclassified as passing.

Host load was checked throughout. A later indexing/test-service spike reached
105.22 during the screen matrix; the queued menu/fault driver was held and resumed
when one-minute load fell below eight. A further post-build spike occurred during
the final fault/control phase. Host/system services were not modified to obtain
passing results. Full build logs and strict success/error validation are retained
with the final UI outputs.


### Select button during conversation deselection (2026-12-08)

The user recording showed Select moving abruptly as the conversation closed.
A recorded `close-then-reopen` reproduction found a 64 pt final jump: the list
inset and navigation-bar occlusion reserved the same toolbar region twice.
The fix respects the stricter trailing boundary once, retaining UIKit's live
sidebar animation and the settled navigation-bar appearance.

`select-deselect.suite.json` requires the Select bar to stay 20 pt inside the
list's trailing edge, and its public UILabel to stay 16 pt inside the bar, both
within 1 pt throughout the first sidebar transition and its settling interval.
The first check rejected the original trace with a 63.93 pt worst error
(`/tmp/sidebar-select-before/regression-check`). Both checks measured 0.0 pt
worst error after the fix (`/tmp/sidebar-select-fixed/run-01`).

Verification on iPhone Duo 3 (iOS 27.3):

- Native Swift Testing `testLandscapeSelectMotionDuringDeselect()` passed in
  light and dark appearance, including all 13 original scenario checks and both
  additional checks (`/tmp/sidebar-select-native`).
- Twenty valid normal-speed repetitions passed the original 13 and additional
  two checks. These were 19 of the first 20 attempts plus one additional attempt
  (`/tmp/sidebar-select-20`, `/tmp/sidebar-select-additional`). Original run 15
  remains inconclusive because of a 72.8 ms sample gap against the unchanged
  50 ms limit; its artifacts were retained.
- Row-tap and sidebar-button deselection recordings at normal speed and Slow
  Animations passed the pixel check (117, 121, 287 and 287 frames respectively).
  Consecutive-frame review confirmed Select follows the list without the final
  jump (`/tmp/sidebar-select-recordings/*-review.jpg`, original MP4s alongside).
- `reselect-during-close`, `contact-title`, and `contact-title-expanded` passed
  all checks (`/tmp/sidebar-select-related`), as did all four ordinary-open
  setup runs, including optional checks.

The production suites in `AnimationTestingSupport.swift`, package pins and all
40 snapshot reference images remain unchanged. Source rules and the eight test
selection/discovery and six selection-video unit checks passed.

The landscape screen matrix also passed all 18 checks (nine light, nine dark;
zero failures or skips) against the existing references in
`/tmp/sidebar-select-snapshots`. Both exported screen montages were reviewed.


### Divider reaches the screen edge during deselection (2026-12-09)

The divider followed the inset scrolling list while the detail followed the full
list column. During deselection the list reserves the vertical toolbar, causing
the divider to lag the detail by up to 83.9 pt and disappear beside the toolbar.
Anchoring the divider to its existing list-column host fixes the boundary without
changing the sidebar spring, pane motion, scrolling or inspector reparenting.
It now travels with the detail past the toolbar to the screen edge before hiding.

The supplemental `divider-motion.suite.json` requires `divider.maxX` to match
`detail.minX` within 1 pt through closing and reopening. The native
`testLandscapeSelectMotionDuringDeselect()` evaluates it alongside the original
13 checks and the two Select checks, and also requires the last visible closing
sample to reach within 1 pt of the screen edge. Existing production suites,
50 ms sampling limits, package pins and snapshot references are unchanged.

Evidence on iPhone Duo 3, iOS 27.3:

- The baseline `/tmp/sidebar-select-fixed/run-01` fails the added closing check
  with 83.9 pt error (`/tmp/sidebar-divider-before-check`). This is a valid
  normal-speed trace of the immediately preceding build.
- `/tmp/sidebar-divider-fixed/run-01` passes all 17 checks, with 0.0 pt divider
  error in both directions. The last visible edge is 950.35 pt on a 951 pt window.
- Twenty valid normal-speed repeats pass the original and supplemental checks:
  18 of the first 20 attempts plus two additional attempts
  (`/tmp/sidebar-divider-repeats`, `/tmp/sidebar-divider-additional`). The first
  and ninth original attempts remain inconclusive for sampling gaps; no findings
  were reclassified or tolerances changed.
- The first Slow recording remains inconclusive for 69.7/61.7 ms sampling gaps
  (`/tmp/sidebar-divider-slow`). A second recording passes all original and
  supplemental checks (`/tmp/sidebar-divider-slow-additional`): 0.0 pt divider
  error across 299 closing and 301 reopening frames, last visible edge 950.43 pt.
  Review sheets and upright previews are beside the original recordings;
  `last-30-frames.jpg` preserves consecutive 60 fps endpoint frames.
- The first related reselection run remains inconclusive after a delayed
  transition left no settled observation window (`/tmp/sidebar-divider-related`).
  The additional run passes unchanged checks.

The initial fresh baseline capture `/tmp/sidebar-divider-before` used the user's
existing Slow Animations setting without scaling scenario delays. Its missing
completion anchors are not valid evidence of a product failure. The valid prior
normal-speed baseline above provides the reproduction. Slow verification uses
`--time-scale 10`, and the user's original Slow setting is restored after checks.


`--divider-after-contact --record` passed all ten screenshots after three cycles
of reselection, expansion/restoration and contact opening/closing, plus scrolling
(`/tmp/sidebar-divider-contact`). Normal and Slow sidebar-button recordings were
also reviewed, including consecutive normal-speed motion frames; the existing
Select pixel check passed 103 and 305 frames respectively
(`/tmp/sidebar-divider-sidebar-normal`, `/tmp/sidebar-divider-sidebar-slow`).
The sim-use cached-process warnings during setup correspond to the scenario
runner's explicit app relaunches; the recordings include the selected initial
conversation and the actual closing transition.


The native Swift Testing case passed in light and dark appearance with one test,
zero failures and zero skips per result bundle (`/tmp/sidebar-divider-native`).
Attachments contain all 13 original, two Select and two divider checks passing;
the additional last-visible-screen-edge assertion passed in both cases. The three
related scenarios passed all 9/10/10 checks in
`/tmp/sidebar-divider-related-additional`. Source verification, eight discovery
unit tests and six selection-video unit tests passed.


The landscape snapshot matrix passed all 18 tests (nine light and nine dark,
zero failures or skips) against unchanged references
(`/tmp/sidebar-divider-snapshots`). Both exported screen montages were reviewed.
The app remains installed on Duo 3; its original Slow Animations setting (enabled)
and light appearance were restored after verification.

### Search field drawn outside the list during deselection (2026-12-10)

A user recording showed the list's search field sliding sideways ahead of and
behind the rows while a conversation was deselected and reselected. The drift
also reproduces on 0e1e326, before the 2026-12-10 refactoring.
`SearchBarAligner` corrected UIKit's floating rendering host by comparing its
target with the field's layout frame inside that host. UIKit also animates the
field itself toward its new layout. At the start of deselection the aligner
therefore saw the field on target while it was drawn up to about 98 pt to the
left, partly off screen, and it then caught up faster than the list. The aligner
now measures the field's presentation layer, where it is drawn. The left-edge
target, the update-link timing and the stopping rule are unchanged. At rest the
presentation and model layers agree, so settled positions are identical: the
final drawn field stays at 353.5 pt in both builds.

The `search` probe tracks the native field, found once through UIKitCorePrivate
and reused while it stays in the window, so a hierarchy search does not add work
to every measured frame. `search-motion.suite.json` requires the drawn field to
stay horizontally inside `list` within 1 pt through both `transition.sidebar`
windows of `close-then-reopen`. The native
`testLandscapeSelectMotionDuringDeselect()` evaluates the same checks. Existing
suites, tolerances, sampling limits and snapshot references are unchanged.

Evidence on iPhone Duo 1, iOS 27.3:

- With the previous aligner, `close-then-reopen` fails `search-stays-in-list-0`
  in 3 of 3 normal-speed runs: the drawn field reaches x −65 pt, about 76 pt
  outside the list. Reopening passes.
- With the fix, both checks pass in 5 of 5 normal runs and in a Slow Animations
  run (`--time-scale 10 --expect-slow-animations enabled`, 300/301 frames).
  Normal and Slow recordings were reviewed frame by frame: the field moves with
  the rows in both directions.
- An earlier version of the probe searched the window on every frame. That left
  `main-thread-during-selection` in `open-conversation` inconclusive in 2 of 3
  runs, so the probe now reuses the field it found. After that change,
  `open-conversation` and `close-then-reopen` pass 5 of 5 runs.
- All 17 scenarios ×3 compared with the previous build by `characterize.py`.
  The new `search` element is reported as added. `rotate-during-open` stays
  inconclusive 3 of 3, as before the change. Two failures of the existing
  0.8 s settle window in `switch-during-open` and `open-reverse` changed
  `titleAlignmentActive` 2–35 ms too late. The unmodified previous build fails
  `switch-during-open` 3 of 3 the same way on this host. `open-reverse` passed
  3 of 3 when rerun. Remaining differences are sampling artefacts also present
  in the baseline raw traces: a single mid-commit scrub sample, a reversal
  minimum after a 137 ms sampling gap, and a settled window the baseline lacked.
- `ui_snapshots.py` landscape light/dark passed all 22 jobs against unchanged
  references, including the native `AnimationIntegrationTests`. An earlier
  matrix run was discarded because another session installed a different build
  on the same simulator during it. Source verification and 43 Python unit tests
  passed. Slow Animations (enabled) and light appearance were restored.

### Completed result publication

The raw trace is saved before display-lifetime checks are resolved. In the
captured Slow Animations case, the runner's former 300 ms wait copied the initial
wildcard suite while the app was still resolving it. That copy reported low
coverage for rows 11 and 12. The completed suite passed all 20 checks against
the exact same trace, with the original coverage, frame-count and motion limits.

The app now atomically writes `<scenario>.ready` after saving the completed suite.
Its contents match the runner's unique `ANIMATION_TESTING_RUN_ID`. Simulator and
device runners require that publication before copying either file; a stale
marker from an earlier launch cannot satisfy it. A timeout remains inconclusive.
The native adapter already waits for the completed UI payload.

### Geometry and callback measurements

Geometry is recorded after Core Animation commits, using the original published
probe clock. Callback checks replay the same scenario separately with the
published probe's `samplesGeometry: false` configuration. This avoids counting
geometry observation as part of the callback workload and avoids after-commit
coalescing. The native adapter and `run.py` evaluate the exact original callback
check subset on that event-only trace. No frame timestamps, event anchors,
windows, frame requirements or limits are rewritten.

The runs must match the app build, scenario actions, time scale, defect,
appearance, Dynamic Type, window, device and Slow Animations state. A missing or
mismatched cadence run cannot pass. Callback success cannot erase any geometry
failure. The separation fixture checks those conditions; the experimental
120 ms main-thread stall must still fail the original 50 ms callback check.

CLI output keeps the original `geometry-report.json`/`.txt`, original geometry
trace and suite, and `cadence/trace.json`, `suite.json` and `report.json`. The final
report combines only callback results from the second run. Callback finding
times and frame indices belong to the cadence trace, rather than the geometry
recording. Native attachments preserve the same two original traces and suites.
The opening test additionally locks its original 50 ms limit, three-observation
minimum and selection window, and requires all optional diagnostics to pass.

When verifying Slow Animations, pass `--expect-slow-animations enabled` in
addition to `--time-scale 10`. Time scale schedules the scenario; it does not
enable Simulator Slow Animations. The runner requires the probe's measured
animation-speed calibration to report the expected state. A mismatched state
remains inconclusive before evaluation, with its original trace retained.

On this simulator runtime the Simulator setting is the stateful notification
`com.apple.UIKit.SimulatorSlowMotionAnimationState`: set its state and then post
the same notification. Restore the previous state after the recording. Do not
infer activation from notification success; require the calibration above.
