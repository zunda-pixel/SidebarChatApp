# UI tests

`SidebarChatAppUITests` drives the app with real touches through XCUITest, so it can check what
`sim-use` cannot do on a physical device, such as long presses. It uses
[swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing), pinned to 1.19.7.

## Tests

`AppScreenSnapshotTests` compares full-screen snapshots of each screen, to catch unintended visual
changes anywhere in the app. Each test needs one layout and skips in the other.

| Layout | Screens |
| --- | --- |
| Inner portrait, bottom tabs with split Chat | Home, Home detail (Item 3), Chat list, Chat selection mode with two rows checked, split conversation (Taylor Reed), contact inspector, Meeting Place |
| Landscape, sidebar | Home, Home detail, Chat list beside the sidebar, conversation in split view, expanded conversation, tiled sidebar opened from a conversation, selection mode with two rows checked, contact in the inspector column, Meeting Place in the detail |

`InnerDisplayUITests/testPortraitConversationUsesTwoColumns` checks that the open inner display in portrait keeps the list and conversation visible together, supports expanding and restoring the conversation, keeps the composer above the bottom tabs, and opens the contact from the conversation title. Run with `--orientation portrait --only InnerDisplayUITests`.

`ContextMenuUITests` covers the long-press menus:

| Test | Checks |
| --- | --- |
| `testMessageMenuOpensBelowTheBubble` | Copy above Delete, the menu below a bubble low on the screen, the lifted bubble in its resting color in light appearance and lighter in dark appearance, snapshot of the bubble and its menu |
| `testCopyPutsTheBubbleTextOnThePasteboard` | Copy, checked by pasting into the composer |
| `testDeleteRemovesTheBubbleAndUpdatesThePreview` | The latest bubble disappears, the gap above the composer closes and the row shows the new latest message |
| `testRowMenuDeletesOnlyThatConversation` | Delete in a row's menu, the confirmation dialog, only that row removed, no selection mode, snapshot of the lifted row and its menu |

`SidebarUITests` covers the sidebar's visibility in landscape and skips in portrait:

| Test | Checks |
| --- | --- |
| `testLandscapeChoosingChatKeepsTheSidebarOpen` | With the sidebar open on Home after launch, choosing Chat shows the conversation list beside the sidebar, which keeps its Hide Sidebar button |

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
each combination is one job, and every simulator takes the next job when it is free. Simulators
that were shut down are booted and stay booted. A full run takes about 7 minutes on three
simulators and about 20 minutes on one.

Tests named `testPortrait…` or `testLandscape…` are left out of the other orientation, so name a
test that needs one layout that way. A job fails when any of its tests skips, because a skip means
the simulator was not in the job's orientation. The tests launch the app in English (`en-US`):
line breaks in long messages depend on the simulator's preferred language.

To run once in the current state, rotate first and override the
status bar yourself:

```sh
sim-use ios rotate portrait --device "$SIM_USE_DEVICE"
xcrun simctl status_bar "$SIM_USE_DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=$SIM_USE_DEVICE" -derivedDataPath DerivedData test
```

On a physical iPhone Duo, hold it in the orientation to test, unlocked, and pass a development
team for signing:

```sh
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=<device UDID>" -derivedDataPath DerivedData-device \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=<team ID> CODE_SIGN_STYLE=Automatic test
```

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
