---
name: verify-sidebar-chat
description: Verify SidebarChatApp conversation selection, pane transitions and native controls on iPhone Duo with sim-use.
---

# Verify SidebarChatApp

Run commands from the repository root. Use a dedicated, booted iPhone Duo simulator with its inner display open. Use one session per simulator. The app starts with 20 sample conversations.

## Launch and doctor

```sh
sim-use devices
export SIM_USE_DEVICE='<booted iPhone Duo simulator UUID>'
xcodebuild -project SidebarChatApp.xcodeproj -scheme SidebarChatApp \
  -destination "id=$SIM_USE_DEVICE" -derivedDataPath DerivedData build
xcrun simctl install "$SIM_USE_DEVICE" DerivedData/Build/Products/Debug-iphonesimulator/SidebarChatApp.app
xcrun simctl launch --terminate-running-process "$SIM_USE_DEVICE" com.example.SidebarChatApp
sim-use app-state --device "$SIM_USE_DEVICE" --reset
sim-use describe-ui --device "$SIM_USE_DEVICE"
```

Wait for the launch animation to finish, especially with Slow Animations enabled. The outline should show SidebarChatApp, one Toggle sidebar button, the Conversations heading and sample conversations. Check the device and foreground app again whenever a selector fails.

## Drive and capture evidence

```sh
python3 tests/verify.py --device "$SIM_USE_DEVICE" --record --output /tmp/sidebar-chat-verification
```

With Slow Animations enabled, pass `--settle 5` for the settled-state assertions. The script uses the rendered accessibility tree to locate controls and check settled states. It leaves JSON outlines, a screenshot and, with `--record`, a video. Use a separate output directory per appearance or build. See the [feature map](features/README.md) for visual and timing checks. A passing script alone does not verify intermediate frames, color or drawing.

## Cleanup

After capturing evidence, terminate only the test app you launched with
`xcrun simctl terminate "$SIM_USE_DEVICE" com.example.SidebarChatApp`.
Keep the output directory and restore any Simulator appearance or Slow Animations setting you changed.
