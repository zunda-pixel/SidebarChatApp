# SidebarChatApp

A UIKit chat app built around a tiled sidebar and a list/detail split, tuned for the iPhone Duo's inner and cover displays. It leans on native navigation, scrolling and Liquid Glass, and on carefully measured custom motion where UIKit has none.

Requires iOS 27.3. Licensed under the [Apache License 2.0](LICENSE).

## Demos

### Screen transitions

Opening and closing conversations, the tiled sidebar, expanding the detail and the contact inspector.

https://github.com/user-attachments/assets/26312829-801f-400c-ba86-00f99f0cceb5

### Resizing the divider

Dragging the list/detail divider by its grip. The messages reflow with the detail pane.

https://github.com/user-attachments/assets/183190a3-2b41-4a16-8329-0cc98ba1b83e

### Message input

The glass composer grows with multiline drafts, and sent bubbles travel from the composer into the conversation.

https://github.com/user-attachments/assets/53355033-0968-4fb9-967e-1c6c25529cac

### Search field focus

Focusing search beside a conversation centers the field above the keyboard, then returns it to the list toolbar.

https://github.com/user-attachments/assets/6bf07b51-30ab-403b-b544-2b9b8b1e07d6

### Message context menu

Long-pressing a bubble lifts it alone and opens Copy and Delete below it.

https://github.com/user-attachments/assets/b7488477-148a-450f-b134-f549de7c4a12

### Deleting a message

Deleting a bubble from its context menu closes the gap in the conversation.

https://github.com/user-attachments/assets/8bc1b11b-5974-48d8-a60d-3be1e6bc46f8

### Deleting conversations

Selecting several conversations and deleting them, and deleting a single row from its context menu.

https://github.com/user-attachments/assets/1900b657-fd88-4c9b-8e9d-368776611867

## Development

Open `SidebarChatApp.xcodeproj` in Xcode and run the `SidebarChatApp` scheme.

[ZeroKitSidebarChat](ZeroKitSidebarChat/README.md) is a separate version of the app rendered with ZeroKit.

- [AGENTS.md](AGENTS.md) lists the behavior rules and how each one is verified.
- `python3 tests/verify.py` checks the source rules.
- `python3 tests/ui_snapshots.py` runs the UI and screen snapshot tests.
- [tests/animation](tests/animation/README.md) measures transitions with Animation Testing.
