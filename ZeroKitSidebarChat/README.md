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

## Structure

- `Sources/ZeroKitChatCore/ChatModel.swift` contains the sample conversations, messages, scrolling and spring animations.
- `Sources/ZeroKitChatCore/ChatScene.swift` manages navigation, editing and animation state.
- `Sources/ZeroKitChatCore/ChatRendering.swift` and `ChatDetailRendering.swift` lay out and draw the interface.
- `Sources/ZeroKitChatCore/ChatGestures.swift` handles gestures and keyboard shortcuts.
- `Sources/ZeroKitChatCore/ChatIOSHost.swift` connects the scene to the iOS canvas, keyboard and accessibility actions.
- `iOS/` contains the app entry point.
