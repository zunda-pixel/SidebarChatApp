# ZeroKit Sidebar Chat

A version of SidebarChatApp rendered with [ZeroKit](https://github.com/OskarGroth/ZeroKit) on a single Metal canvas. It installs as a separate app, **ZeroKit Chat**, alongside the original UIKit app.

The app includes Home and Chat navigation, adaptive iPhone and iPad layouts, a resizable conversation split, message and user-name search, multiline drafts, sending and deleting messages, conversation selection and deletion, and contact details. Messages, deletions and drafts last for the current session. The divider position is saved between launches.

## Run

Open `ZeroKitSidebarChat.xcodeproj` in Xcode and run the `ZeroKitSidebarChat` scheme on an iPhone or iPad simulator or device. The app supports iOS 17 and later and requires Metal. For a physical device, select your signing team in Xcode.

The Xcode project is included. After changing `project.yml`, regenerate it with `xcodegen generate` from this directory.

ZeroKit is pinned to commit `5b611422f98e7ff0a13a5cc1202842df504ac5f4`. Its license is included in [ZeroKit-LICENSE](ZeroKit-LICENSE).

## Test

Run the headless tests on macOS from this directory:

```sh
swift test
```

To save rendered screenshots while running the tests:

```sh
ZEROKIT_CHAT_SNAPSHOTS=/tmp/zerokit-chat-snapshots swift test
```

## Animation Testing

ZeroKit Chat records the geometry of the elements it draws and writes traces in the Animation Testing format. The runner compiles the original check definitions from `../SidebarChatApp/AnimationScenario+*.swift` and evaluates all 17 scenarios with those checks and tolerances.

Check out [swift-animation-testing](https://github.com/zunda-pixel/swift-animation-testing) at tag `0.2.0` next to this repository, then run from this directory:

```sh
python3 animation/run.py
```

By default, the runner renders the production scene offscreen on macOS at the iPhone Duo inner-display size, using a fixed 60 Hz clock. This checks layout and motion, but its callback timings do not measure an iOS device.

To run in the installed iOS app on a simulator:

```sh
python3 animation/run.py --device <simulator-udid>
```

Add `--reference-layout` to host the iPhone Duo layout inside the iOS app on another simulator, such as an iPad. The reference layout records real display frames from the iOS app.

Use `--scenario open-conversation` to run one scenario, `--time-scale 10` to slow the animations, `--record` to record the simulator, or `--frames` to save headless frames and videos. Results are written to `/tmp/zerokit-animation-testing`; change this with `--output`.

ZeroKit draws the conversation title directly on its canvas. The `title.hostRestore` events used by the contact checks mark the end of the contact transition, when that title settles.

## Structure

- `Sources/ZeroKitChatCore/ChatModel.swift` contains the sample conversations, messages, scrolling and spring animations.
- `Sources/ZeroKitChatCore/ChatScene.swift` manages navigation, editing and animation state.
- `Sources/ZeroKitChatCore/ChatRendering.swift` and `ChatDetailRendering.swift` lay out and draw the interface.
- `Sources/ZeroKitChatCore/ChatGestures.swift` handles gestures and keyboard shortcuts.
- `Sources/ZeroKitChatCore/ChatIOSHost.swift` connects the scene to the iOS canvas, keyboard and accessibility actions.
- `iOS/` contains the app entry point.
