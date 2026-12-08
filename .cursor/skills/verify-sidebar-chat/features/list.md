# Conversation list and sidebar

## Sub-features

Select, deselect, scroll and toggle the sidebar in light and dark appearances.

## How to get to it (user POV)

Open Chat. Tap the first row, tap it again, then select it with the sidebar open. Also open the tiled sidebar with its button while a conversation is selected. To open an overlay and keep the selection, swipe inward from the left edge. Run `--chat-sidebar-titles` to check that the standard sidebar button clears the selected conversation. Add `--native-overlay` to check that the system edge swipe preserves selection. The test swipes inward from 24 pt inside the left edge and checks that chat 1 and its detail remain selected while the overlay is open and after it closes, in both pane sizes. Simulator input can be delivered as a row tap. If that happens, use the physical-device procedure below.

## Driving it with sim-use

Run the scripted journey. Use `sim-use describe-ui` for the current aliases and `sim-use swipe` within the list to scroll down to row 40 and back. Capture with `sim-use screenshot` or record both directions with `sim-use record-video`.

Check that only the selected row has a tint, that tint does not transfer to recycled rows, and rows never show arrows. Check that the bottom row is reachable and that text stays below the header with regular spacing. The scrollbar belongs to the right of the vertical toolbar when no detail is shown, with the sidebar both open and closed.

To verify that a scrolled list stays put, start the app at the top of the unselected list and run:

```sh
python3 tests/verify.py --device "$SIM_USE_DEVICE" --rows-only --settle 5 --record
```

The test scrolls to the lower rows, selects chat 14 and clears it. It compares the same rows' heights and vertical positions before and after both transitions. Review the recording for transient overlaps or gaps while the panes move.

### Home and Chat separator length

On the iPhone Duo inner display in landscape-left, use light appearance and default text size. Start at the unselected Chat list with the tiled sidebar visible and run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --chat-separators`. Keep `tiled-chat-separators.png`, `list-only-chat-separators.png`, and `chat-separators.png`. The separator starts under the name in all three screenshots. It ends at the list edge beside the toolbar with the sidebar visible or hidden, then stops 36 pt before the divider when a conversation is open. The journey also taps Select and Done and checks the leading and trailing endpoints in `editing-chat-separators.png` and `restored-chat-separators.png`.

### Soft top scroll edge

On the iPhone Duo inner display in landscape-left, use light appearance and default text size. Start at the top with the sidebar closed, select chat 1, and let the selection animation finish.

```sh
sim-use swipe 180,310 180,247 --duration 1
sim-use screenshot --output /tmp/sidebar-soft-edge.png
python3 tests/verify.py --soft-edge-screenshot /tmp/sidebar-soft-edge.png
```

The screenshot check requires FFmpeg. The row highlight and blurred row text should be visible behind the navigation title. The test checks for the final digit of chat 1 next to the title at that height. The title and sidebar button should stay readable, and the effect should stop at the divider. Inspect the same state in dark appearance. At the initial scroll position, the first row should sit below the title.

### Home soft top edge

On iPhone Duo in dark mode, open the inner display in landscape with the sidebar tiled and Home selected. Relaunch at the top of Home and swipe from `450,335` to `450,214` with `--duration 0.8`. Take a screenshot once scrolling settles and run `python3 tests/verify.py --home-soft-edge-screenshot /tmp/home-soft-dark.png`. Check that a row is visible through the soft effect behind the title and that the title remains readable.

### System edge gesture on iPhone Duo

On the physical iPhone Duo, select a conversation and swipe inward from the very left edge. Check that the sidebar overlays the existing panes and that any visible selection tint and the detail title stay present. Dismiss the overlay by tapping outside, then repeat with the detail expanded. After each dismissal, the same detail and size should remain. Use the toolbar sidebar button from the normal detail size to confirm that tiled opening still clears the selection.

### Tab bar on the inner display

Close the Duo simulator with `sim-use ios fold closed`, rotate the cover to portrait, and relaunch the app on Home. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --portrait-tab-bar --settle 3` to check both bottom tabs, the Home navigation title and sidebar button alignment, adding item 21 from the Home navigation bar in portrait and items 22 and 23 from the Home Add button in landscape without moving the list, opening an added item and returning to the list, conversation selection and deselection, and sidebar availability after rotating to landscape and back.

### Tab bar while swiping back

With bottom tabs, launch the app on Home in portrait. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --portrait-swipe-back`. The journey opens a conversation, holds a slow swipe back halfway and fails if the selected tab's tint appears in `swipe-back-midway.png`, then expects both tabs once the list has returned. Review that screenshot: the composer should be the only control at the bottom of the conversation pane. Any iPhone simulator in portrait works, including the Duo cover display.

### Tab bar while opening a conversation

With bottom tabs, show the unselected Chat list in portrait. Start `sim-use record-video --fps 60 --output /tmp/chat-push.mp4`, tap a conversation, wait for the push to settle and stop the recording. Tile the bottom of the frames with `ffmpeg -ss <tap time> -i /tmp/chat-push.mp4 -vf "fps=30,crop=iw:ih*0.14:0:ih*0.86,scale=300:-1,tile=3x10" -frames:v 1 /tmp/chat-push-grid.png`. From the first frame in which the conversation pane enters, neither the tab icons nor the empty glass capsule of the tab bar may appear over the list or the composer.

### Row separators in portrait

On the open iPhone Duo in portrait, capture Home and the unselected Chat list at the top with `sim-use screenshot`. Both lists should have a line above the first row and a line after each visible row, with the same thickness and horizontal insets. Run the portrait tab bar journey to assert that both lists use the same available width.

### Select button during tiled sidebar opening

Use the open iPhone Duo inner display in landscape-left, light appearance and default text size. Open Chat, scroll to the top and select Alex Morgan. With the sidebar closed and the detail settled, record at 60 fps. Tap the selected row at `180,125`, wait two seconds and stop recording. Select Alex Morgan again, start a second recording from the settled split view, then tap the sidebar button at `44,48`. Wait two seconds before stopping.

```sh
sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output deselect-row.mp4
sim-use tap --device "$SIM_USE_DEVICE" --point 180,125
```

Run each recording in its own terminal and stop it with Control-C. Use `open-sidebar.mp4` and `--point 44,48` for the second take. Step through each recording from the first moving frame until the sidebar settles. The full Select label must stay visible and its right edge must move toward the settled position without crossing it or jumping back left. The outgoing detail title must continue behind the clock and exit at the screen edge. Keep both recordings and a before, during and after frame sequence for each.

```sh
python3 tests/verify_selection_video.py --select-button deselect-row.mp4
python3 tests/verify_selection_video.py --select-button open-sidebar.mp4
```

Capture Select in settled split and compact Chat with `sim-use screenshot`. Compare the text weight, glass capsule and button height. The split button should use the same UIKit navigation bar drawing as the compact button and align vertically with the sidebar button.

## Gotchas

Inspect both screenshots and moving frames. Run in both appearances. In dark mode compare unselected rows, the header and the detail pane with the original detail background.

### Chat titles after closing the sidebar

On the unfolded iPhone Duo simulator in landscape, open Chat at the unselected list and close the sidebar. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --chat-sidebar-titles --settle 2`. The journey selects the first chat, opens and closes the sidebar, and expands the detail. The titles should share the sidebar button’s vertical center, and the leading title should start 16 pt from the trailing edge of the sidebar button’s accessibility frame, matching Home.


### List title during tiled sidebar transitions

On the open iPhone Duo simulator in landscape-left, use light appearance, default text size and Slow Animations. Start in Chat with the sidebar closed and select the first conversation. Record at 60 fps with `sim-use record-video`. Tap the selected row to open the tiled sidebar, wait for it to settle, then tap a different conversation to close it. Stop the recording after the new detail settles. Review the entire navigation row frame by frame. The list title must stay readable throughout both transitions, move with the content, and align with the Home title when the sidebar is closed. Keep the recording and note the first failing timestamp if the title vanishes or is obscured.

Run `python3 tests/verify_sidebar_title_video.py /tmp/sidebar.mp4` on the original, unrotated recording. The check requires FFmpeg and reports the first frame where the title is obscured.

Run the `--chat-sidebar-titles` journey to compare the first row’s vertical position with the tiled sidebar open and closed. In the sidebar recording, compare the first row and the outgoing and incoming detail titles against the settled list title row. Their heights should stay steady while they slide horizontally. Keep the first failing frame and timestamp if any moves vertically.

Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --portrait-tab-bar --settle 3` from the Home tab in portrait. In `portrait-chat-tab-underlap.png`, check that conversation rows and separators continue alongside and behind the floating tab bar. The journey also checks that the last conversation can scroll above the bar, that the bar minimizes while scrolling down, and that it returns to its full size after a short upward scroll without jumping to the top.

On the iPhone Duo, use `sim-use record-video --fps 60 --device "$SIM_USE_DEVICE" --output toolbar-scrollbars.mp4`. With the inner display open in landscape, start with no conversation selected and swipe from `180,530` to `180,170`. Select sample conversation 5 with a long message already sent, then swipe from `650,540` to `650,200`. Fold the simulator and use the 466 × 678 cover display with the vertical toolbar visible. Swipe between `180,555` and `180,185` in both the list and a pushed conversation with a long message. If the cover recording is blank, use several `sim-use screenshot` captures while the swipes are running. Review frames where the scrollbar is visible: the full-width list and message indicators must be to the right of the right toolbar, while the split conversation list indicator stays next to the divider. Retain the recordings or cropped frames.

To check scrollbar ownership during selection, use the Duo inner display in landscape with the tiled sidebar open. Start a 60 fps recording, swipe from `500,540` to `500,170` in 0.32 s, and let the list settle. In one `sim-use ios batch`, swipe from `500,330` to `500,465` in 0.21 s, tap `500,450`, wait 0.06 s, and tap `500,450` again. Review individual frames from selection through the end of the transition. The screen-edge thumb must disappear before the detail begins to enter. The list thumb must stay hidden throughout the transition and until the next drag, including any remaining momentum. Then swipe from `180,530` to `180,350` in the settled split list. Its thumb must appear next to the divider and track the list. Retain the recording and frames from the transition and the split-list drag.

### Return to a selected conversation from the Home Screen

On the open iPhone Duo simulator in landscape-left, open Chat, tap Toggle sidebar to tile the sidebar, and select Taylor Reed. Let the sidebar close. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --sidebar-resume`. The journey returns to the app six times from the Home Screen and checks that Taylor Reed stays selected, the sidebar stays closed, and the list keeps its original width. It saves the baseline and return screenshots. Check the intentional edge swipe separately using the system edge gesture procedure above.

### Delete selected conversations

On a disposable iPhone Duo simulator with the sample conversations present, open Chat in landscape-left with Avery Brooks selected. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --conversation-deletion`. Confirm in `selection-toolbar.png` that the native navigation toolbar is at the bottom of the list and the detail composer remains visible. The journey checks Avery Brooks and 6, dismisses the confirmation anchored to the trash button by tapping outside, confirms deletion, then checks both titles are absent after switching to portrait, then checks they return after relaunching the app. It also verifies that the deleted detail closes and neighbouring conversations remain.

### Select conversations with two fingers

Open the unscrolled Chat list on the iPhone Duo simulator with the sidebar closed and Alex Morgan through 4 present. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --two-finger-selection`. The gesture should enter selection mode and check four rows. The four selected backgrounds should join. A tap on the second row should split the background into two groups, and after Done a tap should open a conversation normally.

### Drag across conversation checkmarks

Open the unscrolled Chat list on the iPhone Duo simulator with the sidebar closed. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --checkmark-drag`. The journey enters selection mode, drags one finger down the checkmark column to check four rows, then drags back from a checked row to clear them. It verifies that the visible rows stay in place during both drags and that the checkmark is centered 40 pt from the leading edge in the retained screenshot.

### Dismissing conversation search

On the open Duo in landscape-left, open Chat and Alex Morgan with the tiled sidebar closed and search empty. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --chat-search-dismissal --record`. The journey searches for Alex, closes search, then repeats with an unmatched query. Pass when each close restores the Search placeholder and Alex Morgan, Jamie Chen, Sam Rivera and Jordan Park. Keep the filtered/restored outlines, screenshots and recording. Run `--chat-inputs` from the portrait Chat list as well: choosing a search result must preserve its query and filtered list after rotation.

### Search animation in selection mode

In landscape with the tiled sidebar closed, select Alex Morgan and keep search in the bottom toolbar. Enable Slow Animations from the Simulator Debug menu, noting its original setting. Capture a 60 fps recording with `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output selection-search-morph.mp4`. Tap Select, wait five seconds for the toolbar to settle, then tap Done and wait another five seconds. Stop the recording with Ctrl+C. Review both transitions frame by frame: search must shrink into the trailing trash control on Select and trash must expand back into search on Done, with continuous intermediate widths in both directions. An immediate jump to trash fails even if Done animates correctly. Capture `sim-use describe-ui --device "$SIM_USE_DEVICE" --json` in each settled state: Search must be absent and Delete Selected Conversations present in selection mode, with Search restored after Done. Retain the recording, outlines, and frames showing the initial, intermediate, and final widths. Repeat with Slow Animations disabled to verify normal timing, then restore its original setting. Matching identifiers alone does not establish that this animation works.

On the iPhone Duo inner display in portrait, open Chat at the top of the conversation list. Start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output selection-search.mp4`. Tap Select, wait for the search field to disappear, then tap Done. Review the recording to confirm that UIKit removes the search bar when entering selection and restores it when leaving. The search field must be absent from the accessibility tree in selection mode and present again after Done. The system Done button must animate into and out of the trailing navigation bar position. Check that the trash appears in the list toolbar in both orientations. Keep the recordings and both accessibility outlines.

In the same landscape recording, crop the trailing end of the list navigation bar from the tap on Select until Done settles, for example with `ffmpeg -ss <tap time> -t 1 -i <recording> -vf "fps=30,transpose=1,crop=700:160:540:60,tile=5x6" -frames:v 1 select-button.png` for a raw `sim-use record-video` capture of the Duo inner display. Select must give way to Done alone. A magnifying-glass button must not appear beside Done in any frame.

### Row motion with Slow Animations

1. On the open iPhone Duo inner display in landscape, open Chat with a conversation selected, the tiled sidebar closed, and the first conversation row visible.
2. Enable Slow Animations for the frontmost app from the simulator’s Debug menu. Start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output selection-rows-slow.mp4`.
3. Tap Select, wait five seconds, then tap Done and wait another five seconds. Stop the recording. Repeat with Slow Animations disabled and save `selection-rows-normal.mp4`. Restore the original setting.
4. Compare both recordings frame by frame at each tap. The avatar, title, and preview of the first row should travel through intermediate horizontal positions in both directions without jumping to their final positions, and the travel should take visibly longer with Slow Animations enabled. After Done, follow the leading edge of the first two avatars frame by frame. Each should move directly toward its browsing position and stop there without reversing or overshooting. The checkmarks should leave through the leading edge as the rows slide. The previously open conversation should regain its highlight and stay open. The row order and vertical spacing should stay steady. In light appearance, follow the separator below the second row in the same frames. Its leading edge should stay aligned with the name and preview while its trailing edge stays 36 pt from the divider. Keep both MP4s and frames showing the start, intermediate position, and end of each slow slide.

### Full-width conversation row margins

From the light Chat list at default text size and tint, run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --compact-row-margins --record --settle 5`. The journey checks cover portrait, both cover landscape orientations, in browsing and selection modes. Keep all `margins-*.png` screenshots and JSON outlines. The avatar starts 26 pt from the row leading edge and the text and separator start at 82 pt; selection mode moves both 32 pt right. The trailing inset is 20 pt, or zero when the right vertical toolbar already reserves that space. Review the screenshots against Messages. Run `--chat-separators` afterward in inner landscape to preserve split-view text offsets (102 pt browsing, 134 pt editing), the selected separator's 36 pt trailing gap, and the 20 pt selection-background margins.

### Conversation row menu

With bottom tabs, launch the app on Home in portrait. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --conversation-row-menu`. The journey long-presses Jamie Chen, chooses Delete, confirms in the dialog and expects only that row to disappear, with the list left outside selection mode. In landscape split view, open a conversation, long-press its row with `sim-use long-press`, delete it and check that the detail pane closes. Capture `sim-use screenshot` while the menu is open on the selected row and on an unselected row: the lifted row should have the rounded shape of the blue selection background, the selected row should show no white margin around the blue, and the detail pane must not show through the unselected row. Repeat on an unselected row in dark appearance (`xcrun simctl ui "$SIM_USE_DEVICE" appearance dark`): the lifted row should be dark gray, about `#1c1c1e`, against the black list.

### Inner display portrait split

Use a dedicated Duo simulator. Open it with `sim-use ios fold open`, rotate with `sim-use ios rotate portrait`, then launch Home. Run `python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --orientation portrait --only InnerDisplayUITests` for the automated list/detail, expand/restore and contact-opening assertions in both appearances.

Run `python3 tests/verify_inner_layout.py --device "$SIM_USE_DEVICE" --output /tmp/sidebar-inner-layout` from a fresh Home launch for the automated rotation, contact retention, half-open and cover checks.

For display transitions, start a 60 fps `sim-use record-video` recording. Choose the Chat tab and Alex Morgan in the list. Confirm the Conversations heading and Jamie Chen row remain beside Alex's title and Message composer, with bottom Home/Chat tabs and without a Back button. Rotate landscape-left and back to portrait: retain the conversation and two columns. Open the contact, repeat the rotation and confirm it remains an inspector. Close the contact. Fold half-open in each orientation: keep the list and detail separated at the hinge and check Expand Conversation / Show Conversations. Close the device and rotate the cover to portrait: show a full-width conversation with Back; Back restores the conversation list and bottom tabs. Reopen: restore the inner split layout and bottom tabs in portrait. Capture the settled accessibility outlines and screenshots in each display/orientation, and review the recording for lost selection or blank panes.

Compact-only procedures above (bottom tabs, swipe-back and full-width pushes) use the closed Duo cover, not the inner portrait display. A compact-to-split transition now requires `sim-use ios fold open`; rotation changes the inner tab bar/sidebar placement while keeping Chat split. Keep the inner portrait snapshots as the split-layout references.
