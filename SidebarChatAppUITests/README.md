# UI tests

`SidebarChatAppUITests` drives the app with real touches through XCUITest, so it can check what
`sim-use` cannot do on a physical device, such as long presses. It uses
[swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing), pinned to 1.19.7.

## Tests

`ContextMenuUITests` covers the long-press menus:

| Test | Checks |
| --- | --- |
| `testMessageMenuOpensBelowTheBubble` | Copy above Delete, the menu below a bubble low on the screen, the lifted bubble in its resting color in light appearance and lighter in dark appearance, snapshot of the bubble and its menu |
| `testCopyPutsTheBubbleTextOnThePasteboard` | Copy, checked by pasting into the composer |
| `testDeleteRemovesTheBubbleAndUpdatesThePreview` | The latest bubble disappears, the gap above the composer closes and the row shows the new latest message |
| `testRowMenuDeletesOnlyThatConversation` | Delete in a row's menu, the confirmation dialog, only that row removed, no selection mode, snapshot of the lifted row and its menu |

## Run

The tests run in the orientation the device is in: portrait with bottom tabs or landscape with
the sidebar. XCUIDevice does not rotate the iPhone Duo simulator, so rotate it first.

```sh
sim-use ios rotate portrait --device "$SIM_USE_DEVICE"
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
`__Snapshots__/` next to the test file. References are named by model, orientation, appearance and
text size, for example `message-menu-iPhone19-4-portrait-light-UICTContentSizeCategoryL`. A missing
reference is recorded on the first run and that run fails; run again to compare. Delete a reference
to record it again after an intended change, and review the new image before committing it.

On a device the test cannot reach the references on the Mac, so each cropped screenshot is attached
to the result bundle instead. Export them with
`xcrun xcresulttool export attachments --path <result>.xcresult --output-path <folder>`.

The Testing module is hidden from UI test bundles by default, but SnapshotTesting links it, so the
target sets `TESTING_FRAMEWORK_MODULE_ALIAS_FLAGS` to an empty value.

## Results

2026-12-03, iPhone Duo simulator (iOS 27.3, light, text size L): all four tests passed in portrait
and in landscape, twice each with the final references. Physical iPhone Duo (iOS 27.3, dark, text
size XS) in portrait: all four tests passed in three runs after the tests waited for the push to
finish before pressing. Before that wait, one of three runs of `testMessageMenuOpensBelowTheBubble`
saw no menu after the long press.

Injected regressions were caught: opening the bubble menu above the bubble failed the placement
check, a red lift background failed the color check, and lifting rows without their selection
outline failed the row snapshot.
