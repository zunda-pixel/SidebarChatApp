# UI tests

`SidebarChatAppUITests` uses Swift Testing and XCUIAutomation to drive real touches, so it can check what
`sim-use` cannot do on a physical device, such as long presses. It uses
[swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing), pinned to 1.19.7.

## Tests

`AppScreenSnapshotTests` compares full-screen snapshots of each screen, to catch unintended visual
changes anywhere in the app. Each test needs one layout; the runner excludes the other.

| Layout | Screens |
| --- | --- |
| Inner portrait, bottom tabs | Home, Home detail (Item 3), Chat list, Chat selection mode with two rows checked, full-width conversation (Taylor Reed), contact sheet, Meeting Place |
| Landscape, sidebar | Home, Home detail, Chat list beside the sidebar, conversation in split view, expanded conversation, tiled sidebar opened from a conversation, selection mode with two rows checked, contact in the inspector column, Meeting Place in the detail |

`InnerDisplayUITests/testPortraitConversationPushesFullWidthAndRestoresTabs` checks the full-width list and conversation push, hidden tabs in the conversation, and restored tabs after Back. Run with `--orientation portrait --only InnerDisplayUITests`.

`ContextMenuUITests` covers the long-press menus:

| Test | Checks |
| --- | --- |
| `testMessageMenuOpensBelowTheBubble` | Copy above Delete, the menu below a bubble low on the screen, the lifted bubble in its resting color in light appearance and lighter in dark appearance, snapshot of the bubble and its menu |
| `testCopyPutsTheBubbleTextOnThePasteboard` | Copy, checked by pasting into the composer |
| `testDeleteRemovesTheBubbleAndUpdatesThePreview` | The latest bubble disappears, the gap above the composer closes and the row shows the new latest message |
| `testRowMenuDeletesOnlyThatConversation` | Delete in a row's menu, the confirmation dialog, only that row removed, no selection mode, snapshot of the lifted row and its menu |

`SidebarUITests` covers the sidebar's visibility in landscape and is excluded from portrait jobs:

| Test | Checks |
| --- | --- |
| `testLandscapeChoosingChatKeepsTheSidebarOpen` | With the sidebar open on Home after launch, choosing Chat shows the conversation list beside the sidebar, which keeps its Hide Sidebar button |

## Swift Testing and hinge scenarios

`AnimationIntegrationTests` uses the published AnimationTesting adapters and
runs as one serialized Swift Testing suite in the existing UI test target.

| Test | Cases and checks |
| --- | --- |
| `testLandscapeRecordedAnimations` | `open-conversation`, `contact-title`, `contact-title-expanded`, and `reselect-during-close`; evaluates the app's real probe trace with the unchanged production check suite through `AnimationSwiftTesting.expectPasses` and also requires optional results to pass |
| `testLandscapeHingePreservesConversation` | Closed, half-open and open; uses `AnimationHinge.withAngle`, preserves Alex's conversation and newest sent message above the composer, and verifies the original hinge angle and conversation are restored |

Run at normal animation speed on a dedicated Duo simulator, starting with its inner
display in landscape:

```sh
python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --orientation landscape \
  --appearance both --only AnimationIntegrationTests --output /tmp/sidebar-animation-ui
```

The normal script also discovers this suite. Its landscape tests are excluded from
portrait jobs. All UI suites use Swift Testing, including the screenshot comparisons.
The suite owns one app and device at a time; do not run another device-control job on
that simulator concurrently. Physical-device execution has not been verified. Closed
hinge cases require the simulator because the native API cannot reopen a closed
physical Duo.

In Debug, `ANIMATION_TESTING_UI_RESULTS=1` exposes the completed trace and its actual
suite through a transparent accessibility-only result element. The result is compressed
to keep accessibility transfers small. It is added only to explicitly requested
animation runs and draws no pixels. A test-only start button is removed before recording. It supplies a time budget from
the production scenario; the test makes no hierarchy queries during that interval so
accessibility sampling cannot disturb the geometry probe. The UI test decodes the
completed result, attaches the original
trace and suite JSON, and records the report with the Swift Testing adapter. Missing,
malformed, failed or nonpassing results fail the test. Jobs selecting zero tests also fail. Hinge cases attach screenshots.
The Python CLI and its recording/Instruments workflow remain available for longer
animation runs, Slow Animations with `--time-scale 10`, and frame-by-frame review.

Verified on 2026-12-08 with iPhone Duo 3, iOS 27.3: all three recorded scenarios and
all three hinge postures passed in both light and dark appearance. The existing
`InnerDisplayUITests/testLandscapePanesReachTheBottomEdge` also passed in the same
test target. The production check tolerances were unchanged.

## Run

The tests run in the orientation and appearance the device is in, and XCUIDevice does not rotate
the iPhone Duo simulator. `tests/ui_snapshots.py` runs every combination of portrait and landscape
with light and dark appearance. It fixes the status bar at 9:41 with a full battery so the
screenshots do not depend on the clock, and restores the simulator afterwards (status bar,
appearance, landscape).

```sh
python3 tests/ui_snapshots.py --device "$DUO_1" "$DUO_2" "$DUO_3"
python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE"
python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --orientation portrait --appearance dark
python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --only AppScreenSnapshotTests
```

Pass several iPhone Duo simulators to share the work. The app is built once, each test class in
each combination is one job, and every simulator takes the next job when it is free. Animation
timing captures run on one simulator after the other UI jobs finish. Simulators that were shut
down are booted and stay booted.

Tests named `testPortrait…` or `testLandscape…` are left out of the other orientation, so name a
test that needs one layout that way. Swift Testing selectors include argument labels, and the
runner accepts both a bare method name and its full selector. Layout requirements fail if a test
is directly selected in the wrong layout. A skipped test or a selection of zero tests fails the job. The tests launch the app in English (`en-US`):
line breaks in long messages depend on the simulator's preferred language.

To run a suite in the current state, rotate first and override the
status bar yourself. Select a suite that supports that layout:

```sh
sim-use ios rotate portrait --device "$SIM_USE_DEVICE"
xcrun simctl status_bar "$SIM_USE_DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=$SIM_USE_DEVICE" -derivedDataPath DerivedData \
  -only-testing:SidebarChatAppUITests/ContextMenuUITests test
```

On a physical iPhone Duo, hold it in the orientation to test, unlocked, and pass a development
team for signing:

```sh
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=<device UDID>" -derivedDataPath DerivedData-device \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=<team ID> CODE_SIGN_STYLE=Automatic \
  -only-testing:SidebarChatAppUITests/ContextMenuUITests test
```

## Fixtures and migration contract

Every test gets a fresh suite instance. `SnapshotUITestSupport` launches the app in
English, and each test terminates it with `defer`, including after a failed requirement.
The simulator runner builds the app with the `.uitests` bundle suffix so that UIKit
does not restore a divider position dragged in the ordinary app. Run the ordinary
scheme again before installing a development build from the same DerivedData directory.
`UITestAppConfiguration` supplies the 42% split-list width used by the reference screenshots
and animation checks as a launch argument. The minimum-width selection test launches with
a smaller fraction and verifies the 280 pt limit.
`UITestDeviceTrait` owns the device before suite initialization and holds it through
teardown. It serializes cases across different suites as well as within a suite, so
running multiple suites directly in Xcode cannot interleave app or hinge operations.

All former assertions use throwing `#require` checks, preserving the previous
`continueAfterFailure = false` behavior. The numeric tolerances, color checks,
message text, gestures, waits, and screenshot crop regions are unchanged.

Snapshot comparison still uses SnapshotTesting's `.image(precision: 0.99,
perceptualPrecision: 0.98)` strategy. `verifySnapshot` performs the same comparison
and produces the same diff attachments; a non-nil failure becomes a throwing Swift
Testing requirement. Caller file paths, test names, environment suffixes and source
locations are forwarded explicitly. The existing 40 PNG references are not renamed,
updated, or re-recorded by the migration. Cropped PNGs are still attached on both
simulators and physical devices.

## Snapshots

Snapshots are compared only on the simulator, where the test reads and writes the references in
`__Snapshots__/<test class>/` next to the test file. References are named by test, model,
orientation, appearance and text size, for example
`testPortraitConversation.conversation-iPhone19-4-portrait-light-UICTContentSizeCategoryL.png`.
Comparisons allow 1% of pixels to differ by up to 2% perceptually, which absorbs antialiasing but
not a moved or recolored control. A missing
reference is recorded on the first run and that run fails; run again to compare. Delete a reference
to record it again after an intended change, and review the new image before committing it.

On a device the test cannot reach the references on the Mac, so each cropped screenshot is attached
to the result bundle instead. Export them with
`xcrun xcresulttool export attachments --path <result>.xcresult --output-path <folder>`.

The Testing module is hidden from UI test bundles by default, but SnapshotTesting links it, so the
target sets `TESTING_FRAMEWORK_MODULE_ALIAS_FLAGS` to an empty value.

## Results

Hinge layout synchronization, 2026-12-08: native angle readback can complete before
the display and pane layout change. Each scoped body now waits for three consecutive
observations of the cover layout, panes on opposite sides of the reserved hinge band,
or the full-open 42% list layout. After restoring the original angle, it also waits
for the original full-open layout before the existing conversation assertions run.
The existing 20 s UI timeout, 0.001 rad angle tolerance, title/composer/newest-message
hittability and 1 pt message clearance are retained. All six posture/appearance cases
passed in `/tmp/sidebar-animation-integration-final`.


Search toolbar containment fix, 2026-12-08: automatic bar integration promoted the
list's active search into the split container, whose bounds include the offscreen
detail pane. The field was laid out beyond its visible column and disappeared from
the accessibility query. Setting the primary navigation controller's
[`barContainerBehavior`](https://developer.apple.com/documentation/uikit/uinavigationcontroller/barcontainerbehavior)
to `.local` keeps the native toolbar inside the list column.
`ConversationSearchUITests` additionally checks focused hittability, horizontal
bounds, clearance above the software keyboard, and the displayed query. It retains
all existing zero-results, guidance, clearing and filtering assertions. The original
app screenshot attachment is retained alongside an orientation-normalized screen
capture for visual review on Duo.

The full-screen matrix passed all 32 comparisons in portrait/landscape light/dark
with both fixes applied: `/tmp/sidebar-search-contact-snapshots`. Reference paths,
PNG hashes, crop regions, and 0.99/0.98 image precision remain unchanged.
The search test passed all four orientation/appearance combinations in
`/tmp/sidebar-search-fixed-matrix`, including keyboard clearance and visible query
checks. The normalized light/dark search screenshots were visually reviewed. Together
these runs resolve all four contact/search failures reported by the migration baseline.


Contact inspector width fix, 2026-12-08: UIKit's automatic minimum left only 280 pt
for the contact content, narrowing the inspector from the reference's 404 pt to
364 pt once its 84 pt trailing safe area was included. Setting the content minimum
to 320 pt restores the existing layout while allowing UIKit to choose larger widths.
`testLandscapeContact()` now checks the pane width as well as its unchanged image
comparison. Both landscape appearances passed in `/tmp/sidebar-contact-width-verified`.
The 40 PNG reference paths and SHA-256 hashes remain unchanged.


Swift Testing migration, 2026-12-08, iPhone Duo 3 (iOS 27.3, inner display, text size L):
all 28 former XCTest methods were discovered and exercised in their supported layouts,
with 64 of 68 executions passing and no skipped tests. The 40 reference PNGs had the
same paths and SHA-256 hashes before and after the run. Full-screen snapshots passed
30 of 32 comparisons; all eight cropped menu comparisons passed.

The four migrated-test failures from that baseline also reproduced with the original XCTest
sources: the landscape contact snapshot differs from its reference in both appearances,
and the landscape search field disappears from the accessibility query when typing
begins. The contact difference was confirmed before migration in both appearances;
the search error was reproduced from commit `62a0bea` in a separate checkout. These
failures were retained at the migration baseline; the contact and search fixes above
now resolve them with the same reference images and comparison criteria.

The full run also exercised the existing AnimationTesting integration suite. Its first
open-conversation capture was inconclusive in both appearances because the initial
sample gap exceeded 100 ms (110.3 ms light, 101.2 ms dark). One closed-hinge case also
failed to obtain the newest message's hittability. These results are retained separately
from the migrated-test results. A follow-up light run passed all three hinge cases,
but again reported insufficient initial samples (128.3 ms) and a contact-title-expanded
check failure. Running the original integration source from `62a0bea` reproduced both
the initial-sample failure (103.1 ms) and a contact-title-expanded failure. No animation
thresholds were changed.

A direct three-suite diagnostic run serialized app ownership successfully and passed
the landscape bottom-edge check, but Home's snapshot differed after hinge operations
because the native sidebar width had changed. That diagnostic failure is retained in
`/tmp/sidebar-swift-migration-multisuite-light.xcresult`; the standard matrix's Home
comparisons passed in all four layouts and appearances. The migration does not reset
native layout preferences or replace reference images to accommodate them.

Full run artifacts: `/tmp/sidebar-swift-testing-migration-full`; original XCTest
comparisons: `/tmp/sidebar-xctest-migration-before` and
`/tmp/sidebar-xctest-search-baseline.xcresult`. Original integration comparison:
`/tmp/sidebar-animation-original-baseline.xcresult`. A final direct selection of
`InnerDisplayUITests/testLandscapePanesReachTheBottomEdge()` and `SidebarUITests`
passed both tests with shared device ownership in
`/tmp/sidebar-swift-migration-device-ownership.xcresult`. Build-for-testing, the six
discovery/source-structure unit checks, and `python3 tests/verify.py` also passed.


Screen snapshots, 2026-12-04 on the iPhone Duo simulator (iOS 27.3, text size L): with references
recorded in all four combinations of orientation and appearance, a second full run of
`tests/ui_snapshots.py` passed every test in every combination. A 2 pt smaller bubble corner radius
together with the composer 4 pt higher failed exactly the three landscape screens that show
messages (conversation, expanded conversation, selection mode beside a conversation), and the
other five landscape screens passed.

Menus:

2026-12-03, iPhone Duo simulator (iOS 27.3, light, text size L): all four tests passed in portrait
and in landscape, twice each with the final references. Physical iPhone Duo (iOS 27.3, dark, text
size XS) in portrait: all four tests passed in three runs after the tests waited for the push to
finish before pressing. Before that wait, one of three runs of `testMessageMenuOpensBelowTheBubble`
saw no menu after the long press.

Injected regressions were caught: opening the bubble menu above the bubble failed the placement
check, a red lift background failed the color check, and lifting rows without their selection
outline failed the row snapshot.


Animation integration follow-up, 2026-12-08: the recorded scenarios now explicitly
reject non-passing optional results as well as retaining the published adapter's
required-check assertions. The suite definitions and tolerances are unchanged.
Five native ordinary-open iterations passed all 14 checks each
(`/tmp/sidebar-animation-root-repeat.xcresult`). A later full light/dark run
passed the contact scenarios and hinge postures, but ordinary-open lacked timing
evidence under extreme host load; the light open also exceeded its duration
budget. Keep these failures in `/tmp/sidebar-animation-integration-complete`.
The final full-screen matrix was stopped during that host overload, and is not
reported as a pass. The single existing landscape conversation snapshot passed;
all 40 image references are unchanged. See the current evidence and outstanding
verification in [Animation Testing scenarios](../tests/animation/README.md#swift-testing-integration-corrections-on-2026-12-08).

Split-destination bar regression, 2026-12-08: making both Chat navigation
containers local also moved Meeting Place's native Back control into the detail
navigation bar and centered its title. The dark full-screen reference rejected
this; the light image happened to remain within the existing pixel tolerance.
`testLandscapeMeetingPlace()` now retains the image comparison and additionally
checks the title against the body's leading edge within 1 pt, Back in the
rightmost 84 pt, and the original conversation title position within 1 pt after
Back, with a hittable composer. The new position checks both failed on the
unfixed light build (`/tmp/sidebar-meeting-bar-before`).

The detail and outer Chat navigation containers now use automatic integration
for pushed destinations and local bars for the conversation. Both will-show and
did-show callbacks reconcile the policy, including cancellation. The existing
references and added position checks pass in light and dark
(`/tmp/sidebar-meeting-bar-fixed-containers`). The unchanged
`tests/verify.py --detail-push --record --settle 2` journey also passed;
`/tmp/sidebar-meeting-bar-push/transitions.mp4` and its consecutive push/pop frames
were reviewed: navigation stayed horizontal in the detail pane, the list stayed
in place, and switching conversations while pushed returned to the new conversation.

### Native timing without system-log reflection

Recorded-scenario launches set `OS_ACTIVITY_MODE=disable` and attach that setting
as `measurement-environment.txt`. This excludes XCTest's synchronous UIKit
accessibility logging from the measured process. AnimationTesting's in-process
trace, original suites, optional assertions, 50 ms callback limit and minimum
three samples remain active. Other UI launches retain their normal logging.

`AnimationIntegrationTests/rejectsInjectedMainThreadStall()` is a positive control
compiled only with `ANIMATION_TESTING_DEFECTS`. It shares `measurementLoggingMode`
with the recorded scenarios, injects the existing 120 ms main-thread defect and
requires the original callback check to fail. Run it after an error-free
`TEST BUILD SUCCEEDED` from this build:

```sh
sim-use ios fold open --device "$SIM_USE_DEVICE"
sim-use ios rotate landscape-left --device "$SIM_USE_DEVICE"
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=$SIM_USE_DEVICE" -derivedDataPath /tmp/sidebar-animation-clean-defects \
  -clonedSourcePackagesDirPath "$PWD/DerivedData/SourcePackages" \
  -disableAutomaticPackageResolution \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) ANIMATION_TESTING_DEFECTS' build-for-testing

xcodebuild test-without-building \
  -xctestrun /tmp/sidebar-animation-clean-defects/Build/Products/*iphonesimulator*.xctestrun \
  -destination "id=$SIM_USE_DEVICE" \
  '-only-testing:SidebarChatAppUITests/AnimationIntegrationTests/rejectsInjectedMainThreadStall()'
```

Verified at `/tmp/sidebar-native-delay-control.xcresult`: one control passed with
zero skipped tests, while its attached original callback report detected two
intervals above 50 ms, with a 142 ms maximum. The control is absent from ordinary
builds, so the normal integration run has no additional skipped test.


### Conversation size controls in the vertical toolbar

`VerticalToolbarUITests` checks Expand Conversation and Show Conversations inside
the right vertical toolbar, at the same position within 1 pt, after contact
opening/closing and conversation deselection/reopening. It rejects a control in
the horizontal title bar and a stale Home Add action in Chat. The Meeting Place
screen test also checks the restored size control after Back. Run the new suite
in landscape, light and dark, through `tests/ui_snapshots.py --only VerticalToolbarUITests`.

Verification on iPhone Duo 3, iOS 27.3 (2026-12-09): the new test rejected the
original build for both controls' horizontal/vertical positions
(`/tmp/sidebar-vertical-control-before`). The final extended test passed in light
and dark (`/tmp/sidebar-vertical-native`), including contact and selection round
trips. The production `expand-restore` recording passed all 17 existing checks
(`/tmp/sidebar-vertical-expand`); its `resize-review.jpg` and upright
`resize-landscape.mp4` were reviewed. UIKitCorePrivate and AnimationTesting pins,
production animation suites and snapshot comparison precision remain unchanged.


The full AppScreenSnapshotTests matrix passed all 32 tests (nine per landscape
appearance and seven per portrait appearance, zero failures/skips) in
`/tmp/sidebar-vertical-screens`. All four exported screen montages were reviewed.
The 40 reference files remain byte-for-byte unchanged. The existing expanded
conversation reference is pixel-identical in both appearances after this fix;
this restores the intended design rather than introducing a new reference.
The two native toolbar tests also have zero failures/skips. Source verification
and all eight discovery tests passed, including discovery of the new suite.


### Message composer background

`ComposerMaterialUITests/testComposerMatchesMessagesMaterial()` compares the
production composer's interior and top/bottom rims against reference crops
captured from ChatKit's `entryViewStatic`, in portrait/landscape and light/dark.
It uses the existing 0.99 pixel / 0.98 perceptual precision, checks neutral color,
and enters/sends a real local draft after leaving the Debug-only fixture.

The standalone [runtime experiment](../tests/experiments/message-entry-glass/README.md)
checks class/selector availability, calls the native configuration, and confirms
that its effect equals public regular glass with `isInteractive = true` on
Duo 3 / iOS 27.3. The production UIView uses that public effect through
UIKitCorePrivate's existing setter; package pins and animation suites are unchanged.
Four native reference captures repeated byte-for-byte at the pixel level after
reducing the exploratory experiment to its checked-in source. Evidence is in
`/tmp/sidebar-native-material-reference` and `/tmp/sidebar-glass-config-inspection.txt`.

The earlier blur-only fix (`7492e4f`) softened text more than Messages and removed
its native rim. Its contrast-at-most-40 assertion encoded that unwanted appearance;
it is superseded by native material snapshots. Those references are produced by
ChatKit, never recorded from the candidate composer. The initial crop test exposed
a one-pixel difference because UIStackView rounds the text view separately; the
comparison now uses the fixed capsule origin vertically and the shared backdrop
marker horizontally, independently of UIStackView rounding, with unchanged precision.

Messages comparison screenshots remain at
`/tmp/sidebar-native-messages-light-overlap.png` and
`/tmp/sidebar-native-messages-dark-overlap.png`. The user authorized sending test
messages. Native Return sent multiple test bubbles in the Kate Bell demo thread;
the remaining partial draft was cleared.

The final native-reference matrix passed all four orientation/appearance cases,
including real draft/send checks, at `/tmp/sidebar-native-material-marker-final`.
Landscape conversation, expanded conversation, contact and Meeting Place snapshots
also passed in both appearances at `/tmp/sidebar-contact-screens-final`. The expanded
dark reference restores the native-glass reference from `26c40ea`; all comparison
precision remains unchanged.


### Inner portrait contact presentation

The wide inner portrait display uses a native split inspector beside the existing
live conversation. The ordinary list still uses bottom tabs and pushes conversations
full-width. Narrow cover displays retain the contact sheet. Closing via Close or
the title restores the previous composer width and newest-message gap within 1 pt.
The native split stays alive across inner rotations while contact is open; closing
it restores the normal placement for the current orientation.

`PortraitContactInspectorUITests` covers both close paths, the gap, full-height
trailing placement and native Back. The two portrait contact references are an
intentional sheet-to-inspector change and were reviewed before being accepted;
all snapshot precision is unchanged. The coordinate `sim-use` procedure is in
[the feature instructions](../.cursor/skills/verify-sidebar-chat/features/detail.md#inner-portrait-contact-inspector).
It checks a real back swipe because XCUI's coordinate drag did not initiate that
native gesture on this runtime. The existing hidden-tab threshold is unchanged:
576 blue pixels before, 0 midway, 576 after (`/tmp/sidebar-portrait-contact-latest`, repeated on the final build).
The AX-based inner-layout journey could not start because sim-use returned an empty
Home outline; it is not counted as passing. The cover/inner sheet/inspector round
trip and Close were instead captured at `/tmp/sidebar-contact-fold-final`.

The initial rotation recording reproduced actual missing contact panes on all three
portrait-to-landscape changes. Preparing another split earlier did not solve it;
keeping the same live split removed those empty-pane intervals. Original frames
were reviewed in `/tmp/sidebar-portrait-inspector-live-rotation/failure.jpg`. The
unchanged all-frame avatar classifier still returns failure for 0.050 seconds
around 25.817 seconds: the rotating avatar is partially outside the recording
viewport, while the contact name/buttons remain visible. This raw result remains
in `contact-continuity.json`; it is not an all-frame avatar-check pass.

Final build verification (Duo 3 / iOS 27.3): portrait inspector UI tests passed
in light and dark; contact snapshots passed in all four orientation/appearance
cases (`/tmp/sidebar-contact-inspector-complete`). The earlier focused run also
passed conversation/expanded/Meeting Place landscape snapshots and ordinary
portrait conversation screenshots, totaling 12 relevant screen cases.
`send-message` passed all 8 existing checks, with synchronized video reviewed, at
`/tmp/sidebar-native-glass-animation/send-message`. `expand-restore` first had
a 214.8 ms sample gap while another project's build was active (host load 18.59);
that run remains inconclusive. With one warm-up and unchanged logging, suites
and limits, its recorded recheck passed all 17 checks at
`/tmp/sidebar-native-glass-animation/expand-restore-recheck`; the upright motion
montage was reviewed. Source verification, eight test-discovery checks and four
contact-video classifier unit tests passed. Production animation support and
published package pins remain unchanged. Relative to the original 40-image
baseline, only the two intentional portrait contact references differ; the four
additional composer references come from the independent native experiment.

### Controller property updates (2026-12-09)

Split conversation title content, the expansion control's symbol and accessibility
label, selection summary text, and trash availability and accessibility value are
configured in the owning controller's `updateProperties()`. State changes request
an update explicitly. The title updates before the opening animator measures its
geometry. Trash properties update before the list notifies the split controller.
Summary text updates before `showCount(_:)` returns. The expansion button updates
inside the current animation transaction. All overrides call `super`.

Bar installation, matching search and trash toolbar items, sidebar actions, title
host restoration, and pane geometry retain their existing animation paths.
Static setup in Home and contact screens and compact conversation setup remain at
their existing call sites. They do not repeatedly derive state during layout.

`ConversationSelectionUITests` additionally checks disabled trash at zero, enabled
trash at one, singular and plural accessibility values, and returning from two checked
rows to zero. Existing title, toolbar, contact, animation and snapshot checks are
kept at their original thresholds. Evidence for the migration is retained under
`/tmp/sidebar-properties`. Failed and inconclusive attempts remain separate from
subsequent runs.

On the iPhone Duo simulator with iOS 27.3, selection tests pass in both appearances
with the new trash assertions. Toolbar tests pass in both appearances. The final
landscape matrix passes all 18 screen checks against unchanged references. Both
portrait Meeting Place and selection snapshots pass in light and dark on their
individual runs. The first full matrix retains its two UI interaction failures.

All 17 animation scenarios have three traces before and after the migration.
Additional alternating builds compare `open-conversation`, `switch-during-open`,
`reselect-during-close`, and `send-message` with no differences across three runs
per build. `expand-restore-at-oldest` fails before and after at the same 26 pt title
gap against its existing 39.7 pt expectation. Rotation delivery and host load leave
additional failed or inconclusive runs. Those results and the unfiltered
`characterize.py` reports remain in the evidence directory. No timing, geometry,
or snapshot tolerance was changed.

Slow Animations geometry checks pass for `open-conversation`, with the existing
normal-speed duration check unsupported in Slow Animations. `contact-title-expanded`
passes with an aligned recording and reviewed consecutive endpoint frames.
`contact-title` passes all checks on its additional run without recording. The
first Slow contact recording retains its sampling gap and failed marker alignment.
Slow Animations is restored to its original disabled setting after verification.

The native `AnimationIntegrationTests` suites remain unsuccessful. All hinge
cases pass in both appearances. Light contact, reselection, and deselection cases
pass. Native opening has too few selection samples in both appearances. Dark
contact and deselection also have sampling gaps, and reopening settles after its
existing final-state deadline. An additional run of the four recorded cases with
the verified pre-migration app also leaves opening inconclusive, with two samples
where three are required. This control does not establish that every native
failure predates the migration. The native reports remain available alongside
the passing screen, paired-build, and Slow Animations checks.

### Oldest-message title clearance (2026-12-09)

The scroll inset used the navigation bar bottom and left the oldest bubble 26 pt
below the 48 pt title capsule. The existing animation check requires 39.7 ± 1 pt.
The inset now also reserves 24 pt below the live title view. The list section adds
16 pt, giving a 40 pt gap without changing the existing expectation or tolerance.
The composer-side inset and newest-message position are unchanged.

`testLandscapeOldestMessageKeepsTitleGapDuringResize()` passes in both appearances,
checking the native scroll limit in split, expanded and restored layouts. The
unchanged `testLandscapeConversation()` reference also passes in both appearances.
The original failing traces and new checks are in `/tmp/sidebar-regressions` and
`/tmp/sidebar-properties/before/expand-restore-at-oldest`. The separate row-motion
finding near the composer remains under investigation.

### Oldest-message cell reuse (2026-12-09)

During expansion the collection view laid out its new width with its old scroll
offset before restoring the oldest-message anchor. It recycled a visible row and
animated its replacement from another cell’s 44 pt displaced position. The flow
layout now proposes the oldest offset before cell layout and retains pre-resize
attributes for rows entering during that resize. Reversal captures presentation
positions; finishing or changing conversations clears the saved attributes.

`testLandscapeOldestMessageDuringResize()` runs the production scenario. Its
all-row continuity check is now required. Coverage is measured during each row’s
UIKit display lifetime, with the same 90% coverage, minimum frames, speed, gap
and position limits. A raw continuity finding is never scoped away.
`testLandscapeMessageDisplayLifetimes()` reproduces the former coverage error
when a row legitimately leaves, and rejects a 44 pt jump, lost samples and missing
lifetime events. Original traces and the resolved suites remain attached.

The oldest-message and lifetime tests pass in light and dark in
`/tmp/sidebar-regressions/native-policy`. The normal-speed aligned recording
`/tmp/sidebar-regressions/oldest-normal-video2` passes every required check.
Earlier attempts retain their sampling-gap inconclusives; the first Slow
recording also failed marker alignment and is not passing evidence.

### Native animation measurement configuration (2026-12-09)

Xcode injected Main Thread Checker and Thread Performance Checker into native
animation captures. Removing their `DYLD_INSERT_LIBRARIES` entries and disabling
the legacy target-app flags did not disable Main Thread Checker on this Xcode.
An experimental Xcode test plan showed that the generated
`RuntimeDiagnosticsPolicy.XCTMainThreadCheckerDetectionPolicy.detectionEnabled`
also controls target-app launches. The capture manifest now disables both
checker policies and legacy flags and removes only their injected libraries.
It preserves unrelated policies, their severities and all other injected libraries.

`tests/ui_snapshots.py` creates that manifest once and shares it read-only among
capture jobs. Hinge cases run separately with the original manifest, as do
ordinary UI and screen tests. The app records loaded checker images in its trace,
and native tests require their absence. This checks actual loading rather than
assuming that a configuration flag took effect.

The injected-stall control passes with the corrected policy in
`/tmp/sidebar-regressions/native-delay-control/policy/result.xcresult`: the
original callback check rejects the 120 ms delay while neither checker is loaded.
The earlier flag-only and launch-environment experiments remain unsuccessful
and are retained beside it. All sampling counts, gap limits and geometry
tolerances remain unchanged. Checker removal alone did not establish a complete pass for the short
opening-selection window. Native capture completion remains unverified on the appearance-preserving layout.
The `native-stable-primary` experiment passed timing but failed unchanged screen
references, so its column-width change was rejected.

Automatic XCTest screen recordings are also disabled only for timing captures
(`SystemAttachmentLifetime=keepNever`). Simulator capture-service logs confirmed
that the original configuration started a 30 fps H.264 recording for every case;
the capture configuration starts none. User JSON attachments remain enabled,
and hinge and snapshot jobs retain the original configuration. Explicit 60 fps
`sim-use` recordings remain a separate visual verification.

Geometry and callback measurement replay the same production scenario in two
phases. The callback phase uses the published event-only probe; both phases
retain the original frame clock, checks, event anchors, limits and sample counts.
Native attachments retain both raw traces and suites plus the geometry and
combined reports. `testLandscapeMeasurementSeparation` rejects incompatible
runs, missing cadence data and attempts to hide a geometry failure with a
callback pass. The opening test also asserts its original three-sample minimum
and 50 ms limit. See [measurement details](../tests/animation/README.md#geometry-and-callback-measurements).

See [handoff status](../docs/agent-handoff-2026-12-09.md) for outstanding validation.
