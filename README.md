# SidebarChatApp

A UIKit chat app built around a tiled sidebar and a list/detail split, tuned for the iPhone Duo's inner and cover displays. It leans on native navigation, scrolling and Liquid Glass, and on carefully measured custom motion where UIKit has none.

Requires iOS 27.3. Licensed under the [Apache License 2.0](LICENSE).

## Demos

Click a preview to play the recording.

### Screen transitions

Opening and closing conversations, the tiled sidebar, expanding the detail and the contact inspector.

[![Screen transitions](docs/videos/ScreenTransition.jpg)](docs/videos/ScreenTransition.mp4)

### Resizing the divider

Dragging the list/detail divider by its grip. The messages reflow with the detail pane.

[![Resizing the divider](docs/videos/DividerResizing.jpg)](docs/videos/DividerResizing.mp4)

### Message input

The glass composer grows with multiline drafts, and sent bubbles travel from the composer into the conversation.

[![Message input](docs/videos/MessageInput.jpg)](docs/videos/MessageInput.mp4)

### Search field focus

Focusing search beside a conversation centers the field above the keyboard, then returns it to the list toolbar.

[![Search field focus](docs/videos/TextFieldFocus.jpg)](docs/videos/TextFieldFocus.mp4)

### Message context menu

Long-pressing a bubble lifts it alone and opens Copy and Delete below it.

[![Message context menu](docs/videos/MessageContextMenuTransition.jpg)](docs/videos/MessageContextMenuTransition.mp4)

### Deleting a message

Deleting a bubble from its context menu closes the gap in the conversation.

[![Deleting a message](docs/videos/MessageContextMenuDelete.jpg)](docs/videos/MessageContextMenuDelete.mp4)

### Deleting conversations

Selecting several conversations and deleting them, and deleting a single row from its context menu.

[![Deleting conversations](docs/videos/MessageDelete.jpg)](docs/videos/MessageDelete.mp4)

## Development

Open `SidebarChatApp.xcodeproj` in Xcode and run the `SidebarChatApp` scheme.

- [AGENTS.md](AGENTS.md) lists the behavior rules and how each one is verified.
- `python3 tests/verify.py` checks the source rules.
- `python3 tests/ui_snapshots.py` runs the UI and screen snapshot tests.
- [tests/animation](tests/animation/README.md) measures transitions with Animation Testing.
