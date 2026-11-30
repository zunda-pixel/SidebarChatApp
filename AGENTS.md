# SidebarChatApp regression rules

Commit each completed fix. Use `sim-use` for simulator or device interaction. Keep changes to UIKit private access in UIKitCorePrivate and call the package from the app. Keep the package pinned to its published tag.

For every user-reported regression, add or extend a check in the same change as the fix. Prefer an automated check of the observable behavior. When automation is impractical, add a reproducible `sim-use` procedure with exact steps, a pass condition, and the evidence to capture. Reproduce the failure before fixing it when possible, then run the new check and the relevant existing checks. Record the rule and its verification method in the table below.

| Rule | Verification |
| --- | --- |
| Keep Slow Animations usable. Animate the live panes. Use the standard sidebar button and native navigation titles. | Source checks and recorded transition review |
| Show one sidebar button. Keep the detail title at the list title's height and at the detail pane's leading edge. Keep preview content inside the detail pane. | Simulator assertions |
| Rows have no arrows. Highlight only the selected row, including after reuse. Tapping the same row clears selection and opens the sidebar. Opening the tiled sidebar clears selection as it moves. UIKit’s built-in left-edge swipe opens an overlay that preserves the current selection and detail expansion state during presentation and after dismissal. | Simulator assertions and physical-device edge gesture check |
| Opening or closing a conversation moves the panes horizontally. Keep rows clear of the title, scroll position steady, row spacing consistent and the bottom reachable. One-line rows share a Dynamic Type-scaled height and keep their vertical positions through selection and deselection after scrolling. The divider stays flush with the list edge, reaches the top and leaves with the detail pane. | Scrolled-row assertions and recorded transition review |
| Keep expansion controls in the right vertical toolbar. Slide the list, its title and its sidebar button together without squeezing the list. Keep the detail title with the detail pane. In expanded detail, keep the title inside the leading edge and center the preview. Allow reversing an in-flight toggle and selecting or deselecting during transitions. | Simulator assertions and recorded transition review |
| Use the native soft top scroll edge effect in the Home and conversation lists. Row text should remain visible through the soft effect behind the title. | Scroll-edge screenshot contrast check and visual review |
| Use the bottom tab bar for Chat and Home on the iPhone Duo inner display in portrait, and restore the sidebar in landscape. Home uses a single navigation controller and uses standard navigation item styling for its list and detail, and matches the Chat title height in portrait. Home provides exactly one sidebar button, aligned with Chat, when the sidebar is available and hidden. | Portrait tab bar assertions |
| Use the native plain list separators in Home and Chat, including above the first row. Use the full available width when Chat is unselected. | Portrait row-width assertions and screenshot review |
| Home starts with 20 numbered rows. UIKit places the Home Add navigation item. Keep it available in portrait and landscape. It appends one numbered row while preserving the scroll position. Tapping a row pushes its detail, and Back returns to the list. | Home row assertions |
| Place the list scrollbar to the right of the vertical toolbar in the list-only layout. Match the original detail background across both panes in dark mode. | Visual review |
| Keep the detail pane at its settled width and the preview at the same height during selection. The title enters intact from the right. Keep the outgoing title visible while it slides out. | Selection video assertions and recorded transition review |

Run `python3 tests/verify.py` for source rules. For the simulator journey and the visual checks, follow [verification instructions](.cursor/skills/verify-sidebar-chat/SKILL.md). Review the recording itself before claiming an animation regression is fixed.
