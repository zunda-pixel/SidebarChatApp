# Detail pane and transitions

## Sub-features

Slide the panes on selection and deselection. Expand and restore the detail using the right toolbar.

## How to get to it (user POV)

Select a sample conversation with the sidebar open, then tap the same row to clear it. Select it again and use the right-side expansion button.

## Driving it with sim-use

Run the scripted journey with recording. For timing checks, enable Simulator Slow Animations and record while using `sim-use ios batch` to send a second tap before the first transition settles. Use the current outline or recording to locate the visible row as it moves. Reverse selection in both directions and press the right toolbar button twice while its animation is in flight.

Inspect intermediate frames. The three panes should slide together without a vertical jump, overlap, or temporary squeeze. Compare successive frames for apparent detail enlargement and premature title disappearance. The title and content should travel with the detail pane. The divider follows the list edge to the top and disappears when the detail closes. During expansion the list title and sidebar button travel with the list, and the right toolbar button remains available.

### Sidebar and title during expansion

On the open iPhone Duo in landscape-left, close the sidebar, select the first conversation, and wait for both titles. Record at 60 fps with `sim-use record-video`, tap the right toolbar's expand button, wait until settled, then tap restore and stop the recording after both titles return. Check the frames in both directions. The detail title should move horizontally with the messages, and the list title should leave and enter with the list rows. The first message should slide horizontally at a constant height and return to its starting position. Run the `--chat-sidebar-titles` assertions to check the settled first-message frame. Capture the recording and the first timestamp of any title jump, disappearance, or mismatch.

### Transparent detail navigation bar

Open Alex Morgan on the inner Duo in landscape-left, close the sidebar, and swipe
from `680,170` to `680,565` to reach older messages. Record at 60 fps with
`sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --quality 100 --output /tmp/detail-transparent.mp4`.
Swipe from `680,520` to `680,112` over 2 seconds so bubbles pass under the title.
Capture `sim-use screenshot --device "$SIM_USE_DEVICE" --output /tmp/detail-transparent.png`.
Repeat after expanding at `903,148`, then in portrait, in light and dark appearance.
Pass when bubble backgrounds and text keep their normal color behind the navigation
bar, with no top gradient, blur or opaque bar background; retain the title capsule's
glass. Review the recording and screenshots, including at least one blue bubble
beside the capsule at title height. Home and the list retain their soft top effect.

### Message timestamps

On the unfolded Duo in landscape-left, default text size and blue tint, open Alex Morgan at the newest message. Save the settled outline with `sim-use ui --device "$SIM_USE_DEVICE" --json --no-raw > timestamps-before.json`. Start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output timestamps.mp4`. Leave the opening state on screen for two seconds, run `sim-use swipe 820,335 660,335 --duration 3.3 --delta 3 --device "$SIM_USE_DEVICE"`, then record at least a second of the settled state. Stop recording and run `python3 -B tests/verify_message_timestamps_video.py timestamps.mp4 timestamps-before.json`.

Keep `--delta 3` for each swipe so the recording samples the intermediate positions. Repeat in portrait by choosing start and end points inside the message pane, at the same height and at least 100 pt apart. Repeat with Slow Animations and wait at least four seconds after release before stopping the recording. Review the footage at normal speed and consecutive frames during the drag and release. The composer, conversation title and list stay still. The time text moves inward from the trailing edge while fading in, and stays vertically aligned with its message. On release, it slides back and fades out as the outgoing bubbles return to their starting edge. During a second reveal, start another left drag while the bubbles are returning to verify that they continue from their current position. Run a straight vertical drag within the message pane and confirm that older messages scroll into view without revealing timestamps. Long-press a settled message and confirm that its native menu opens. Keep the outlines and recordings.

### Search and local message entry

On the iPhone Duo inner display, start at the unselected conversation list in portrait with an empty search field. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --chat-inputs --record --settle 3`. The journey filters conversations, opens a result, sends a local message and rotates to the split view to verify both search and the sent bubble. Check that the empty search field shows Search. UIKit places search above the list with bottom tabs and in the list navigation toolbar in split view when the keyboard is hidden. Check that the composer remains below messages and above the software keyboard when visible. Capture the focused composer as evidence. At the default text size, the single-line composer is compact and its ends align with the incoming and outgoing bubbles in the split view. The composer should omit Send when empty and after sending. After typing, the trailing Send button should show a white up arrow in a solid blue capsule wider than it is tall. The screenshot assertion checks that the rendered white arrow is approximately 13 × 16 pt at the default text size. Review the composer-editing screenshot and confirm the send button has a 44 pt tap target.

### Long message drafts

Open Avery Brooks in split Chat on the inner iPhone Duo display in landscape-left at the default text size. Focus Message using `sim-use tap --label Message` and confirm `sim-use keyboard-state` reports `soft`. Enter a long draft using the key sequence below.

```sh
sim-use ios key-sequence --keycodes "$(python3 -c 'print(",".join(["4,40"] * 44 + ["29"]))')" --delay 0.03
sim-use describe-ui --json --no-raw > long-keyboard.json
sim-use screenshot --output end.png
sim-use swipe 490,165 490,380 --duration 0.15
sim-use swipe 490,165 490,380 --duration 0.15
sim-use screenshot --output start.png
sim-use swipe 750,115 750,460 --duration 0.6
sim-use screenshot --output after-dismiss.png
```

Wait for scrolling to settle before taking each screenshot. The end of the draft shows a final line containing `z`. The start screenshot should show the scrollbar near the top without that final line.

Pass if the composer grows upward, stops below the title, and lets you reach both ends by scrolling inside it. The bottom edge keeps its keyboard or resting gap, Send stays on the bottom row, and the message history remains in place during swipes inside the composer. With the keyboard hidden, the same draft can use more height. Keep the three screenshots and the outline with the keyboard shown.

### Single-column chat with bottom tabs

On the iPhone Duo inner display, launch the app on Home in portrait. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --portrait-tab-bar --record --settle 3`. The journey opens a chat full-width with Back and no tabs, rotates to split view with the same chat selected, returns to the pushed conversation in portrait, and uses Back to restore the list and tabs.

For the rotation regression, start at the unselected conversation list in portrait. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --chat-rotation --record --settle 3`. The journey rotates immediately after scrolling and checks that the title and conversation rows are visible at each stop. Keep the recording and accessibility outlines.

For the interactive back gesture, select Alex Morgan in portrait. Swipe slowly from `2,440` to `55,440` and verify that the conversation stays open and the lower tabs stay hidden. Then swipe from `2,440` to `520,440` and verify that the same list and lower tabs return. Capture both swipes in a `sim-use record-video` recording.

### Push navigation from a message

On the inner iPhone Duo display in landscape-left, close the sidebar and select Avery Brooks in split view. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --detail-push --record --settle 4`. The latest message should be visible above the composer before scrolling. The journey scrolls toward older messages to find the meeting-place button, which should push inside the detail pane while the list remains in place. Use the native Back button, reopen the destination, then select Taylor Reed from the list. The new conversation should open directly to its latest message. Keep the recording of both panes.

### Outgoing bubble spacing beside the toolbar

On the inner iPhone Duo display in landscape-left, use light appearance and default text size. Close the sidebar and select Avery Brooks. Capture the settled split view with `sim-use screenshot --output split.png`. Tap the size button at `903,148`, wait for expansion to settle and capture `expanded.png`. Run `python3 tests/verify.py --bubble-toolbar-screenshots split.png expanded.png`. In both screenshots the outgoing bubble should end at the trailing safe-area edge, about 12 pt from the left edge of the button. Keep both screenshots.

### Message text during expansion and restoration

Use light appearance and default text size on the inner iPhone Duo display in landscape-left, at normal speed or with Slow Animations. Leave the conversation list unscrolled, close the sidebar and select Avery Brooks. Swipe down in the messages from `650,200` to `650,520` until “Welcome to Avery Brooks.” is at the top, so the long third message, “I'm free on Saturday. …”, is visible on two lines. Record with `sim-use record-video --fps 60 --scale 1`. Tap the size button at `903,148`, wait until the expansion settles (two seconds, or six with Slow Animations), tap the same point to restore and wait as long again before stopping. Run `python3 -B tests/verify_message_resize_video.py resize.mp4` on the raw capture. The check follows the selected fifth row to find the list edge, then measures the widest incoming bubble and its text in every frame. Long messages and their backgrounds should widen progressively during expansion, with the text reflowing before the pane settles. During restoration, the backgrounds should contract progressively and the text should reflow while the pane is still moving. Keep the recording and note the first failing timestamp if the check reports clipping.

### Title settle after opening

Use the inner iPhone Duo display in landscape-left with light appearance and default text size. Launch the app, select the Chat tab and leave the sidebar closed so the conversation list fills the width. Record one selection from the full-width list and keep at least two seconds of the settled split view.

```sh
output="$(mktemp -d /tmp/sidebar-title-settle.XXXXXX)"
sim-use record-video --fps 60 --scale 0.5 --output "$output/settle.mp4" &
recording=$!
sleep 1.5
sim-use tap --point 500,465
sleep 3
kill -INT "$recording"
wait "$recording"
python3 tests/verify_selection_video.py --settle "$output/settle.mp4"
```

The check requires FFmpeg. It takes the title position from the last frame and follows every frame that shows the whole title near that position. The title must not pass its settled position by more than 3 px and must not leave it after arriving. Before the fix, the title passed its settled position by about 11 px and drifted back over about a quarter of a second after the panes stopped. Review the frames after the panes stop and keep the recording and the reported timestamps.

### Bubbles entering with the tiled sidebar

Use the inner iPhone Duo display in landscape-left with light appearance and default text size. Launch the app, select the Chat tab and open the tiled sidebar with Toggle sidebar so Home and Chat show beside the list. Record one selection and keep the settled split view.

```sh
output="$(mktemp -d /tmp/sidebar-entry.XXXXXX)"
sim-use record-video --fps 60 --scale 0.5 --output "$output/entry.mp4" &
recording=$!
sleep 1.5
sim-use tap --point 520,300
sleep 3
kill -INT "$recording"
wait "$recording"
python3 tests/verify_selection_video.py --sidebar-entry "$output/entry.mp4"
```

The check requires FFmpeg and keeps every frame of the 60 fps recording. It looks at the strip left of the vertical toolbar buttons while the detail enters and fails when an incoming bubble's fill is taller than one bubble, which happens when a copy of the bubble is drawn offset vertically. Before the fix, UIKit sometimes applied a transient leading safe-area inset to the detail while the sidebar hid. The flipped message list was resized inside the animation, its scroll position jumped and returned, and a copy of “They make their own iced tea, too.” drifted up behind the title. The failure is intermittent, so relaunch and repeat the recording at least six times, alternating Sam Rivera and Jordan Park (`520,387`). Before the fix it failed in four of six runs. Review the frames where the pane first appears under the toolbar and keep the recordings.

### First open at a saved divider width

On the Duo inner display in landscape-left (951 × 669 pt, dark, default text size), open Jordan Park. Read the original row width with `sim-use ui` and substitute it for 400 in the first swipe. Drag the native divider past its maximum, then start 20 pt to the right of the settled divider and drag to the minimum. This leaves UIKit remembering a wider column than the app. Confirm the row is 280 pt wide before relaunching.

```sh
sim-use ios batch --step 'swipe 400,335 725,335 --duration 0.7 --delta 5' --step 'sleep 0.85' \
  --step 'swipe 495,335 85,335 --duration 0.9 --delta 5' --step 'sleep 0.9'
sim-use ui
output="$(mktemp -d /tmp/divider-width.XXXXXX)"
xcrun simctl launch --terminate-running-process "$SIM_USE_DEVICE" com.example.SidebarChatApp
sleep 1.3
sim-use tap --point 98,145
sleep 1.1
sim-use record-video --fps 60 --output "$output/first-and-second.mp4" &
recording=$!
sleep 1
sim-use ios batch --step 'tap --point 418,205' --step 'sleep 1.55' \
  --step 'tap --point 118,205' --step 'sleep 1.3' --step 'tap --point 418,285' --step 'sleep 1.35'
kill -INT "$recording"
wait "$recording"
python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario close-then-reopen --record --output "$output/normal"
(
  key=com.apple.UIKit.SimulatorSlowMotionAnimationState
  set_slow_animations() {
    xcrun simctl spawn "$SIM_USE_DEVICE" notifyutil -s "$key" "$1"
    xcrun simctl spawn "$SIM_USE_DEVICE" notifyutil -p "$key"
  }
  trap 'set_slow_animations 0' EXIT
  set_slow_animations 1
  python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario close-then-reopen --record \
    --time-scale 10 --expect-slow-animations enabled --output "$output/slow"
)
```

Review consecutive frames of Jamie Chen opening after launch and Sam Rivera opening after deselection. The divider and detail leading edge must move together to x = 280 pt while the right toolbar stays still. Incoming bubbles must stay clear of the list without a correction at the end. Keep the videos and reports. Require `divider-follows-detail-reopening` within 1 pt and `sizing-within-baseline` in both runs. Run `reselect-during-close` to check interruption, then drag the divider back to its original width.

### Divider on the first open after launch

Use the inner iPhone Duo display in landscape-left with light appearance and default text size. Terminate the app so the recording shows the first selection after launch. Launch it, select Chat in the sidebar and leave the sidebar open. Record selecting Jamie Chen, the second row, and keep the settled split view. With Slow Animations enabled, wait ten seconds after the tap instead of three.

```sh
output="$(mktemp -d /tmp/divider-entry.XXXXXX)"
xcrun simctl launch --terminate-running-process "$SIM_USE_DEVICE" com.example.SidebarChatApp
sleep 3
sim-use tap --point 92,147
sleep 2
sim-use record-video --fps 60 --output "$output/entry.mp4" &
recording=$!
sleep 2
sim-use tap --point 500,180
sleep 3
kill -INT "$recording"
wait "$recording"
python3 tests/verify_selection_video.py --divider-entry "$output/entry.mp4"
```

The check requires FFmpeg and keeps every frame of the 60 fps recording. It takes the divider position from the last frame and fails when a full-height hairline is drawn left of it, or when a lighter column runs through the selected row's highlight. Pass `--row` when selecting another row. The split view installs the list after the Chat view's first layout, so the divider used to be attached to the list edge inside the first sidebar animation. It travelled from the leading edge of the Chat view across the list to its settled position. Later opens in the same launch were unaffected, so always relaunch before recording. Compare the frames with a second open in the same launch: the divider stays just outside the selected row's highlight in both.

### Selection slide regression

Use a light-mode iPhone Duo simulator with the inner display open in landscape-left, default text size and Slow Animations enabled. Scroll to the top and open the sidebar with no conversation selected. The fifth row must be visible. Record this single selection and keep the settled result at the end.

```sh
output="$(mktemp -d /tmp/sidebar-selection.XXXXXX)"
sim-use record-video --fps 60 --output "$output/selection.mp4" &
recording=$!
sleep 1
sim-use tap --label 'Avery Brooks'
sleep 5
kill -INT "$recording"
wait "$recording"
python3 tests/verify_selection_video.py "$output/selection.mp4"
```

Record at full resolution: half-scale compression can erase the moving hairline and leave too few divider frames. The check requires FFmpeg. It compares visible intermediate frames with the settled frame. It tracks row 5 by default; pass `--row N` for another visible row in an unscrolled list. At default text size, rows are 87 pt apart (sample y = 116 + 87 × (N − 1)), and the highlight ends 20 pt inside the list edge. It locates the vertical divider above the rows, verifies that it follows the list edge, and checks that the title keeps the same gap once the title fits onscreen. It infers the list edge from the highlight for frames where video compression obscures the thin line. It also checks title width and leftward motion, and compares the first message's vertical position and offset from the list edge. Review how the right edge enters the viewport and confirm that the pane reveals at its settled width. Keep the recording and the timestamps from the test output. Run `python3 -m unittest discover -s tests -p 'test_selection_video.py'` for the captured row-tracking regression check.

With Avery Brooks still selected and the sidebar closed, start a second 60 fps recording using the same command with `deselection.mp4` as the output. Run `sim-use tap --point 150,465` to tap the selected fifth row, wait six seconds and stop recording.

```sh
python3 tests/verify_selection_video.py --deselection "$output/deselection.mp4"
```

The check verifies a steady horizontal gap between the detail title and first message before the toolbar, then follows the title through the vertical toolbar to the screen edge and requires it to stay absent once the transition settles. In the recording, inspect the frames where the moving title passes behind the clock. The title should continue moving on both sides of the clock, and the digits should remain legible. Keep the recording and the timestamp printed by the check. When the check fails, review the frame at the reported timestamp.

### Rapid reselection

Use the inner display in landscape-left with light appearance, default text size and Slow Animations off. Select Alex Morgan and let it settle. Record at 60 fps and send the two taps in one batch.

```sh
sim-use ios batch --device "$SIM_USE_DEVICE" --step 'tap --point 150,116' --step 'sleep 0.12' --step 'tap --point 430,291'
python3 tests/verify_selection_video.py --interrupted --row 3 reversal.mp4
```

Keep recording for two seconds after the batch. Use the final heading to determine the selected row and substitute its number in the check. The tiled sidebar must reverse before reaching its fully open width, and the full title must be visible as soon as it fits left of the clock. The check measures the continuous sidebar background from the window's leading edge, excluding the avatars in the moving list. Keep the complete recording and the timestamps of any clipped frames.

During the reversal, the list and detail follow independent trajectories. The interrupted check follows the incoming message relative to its title and checks its full width and vertical position. The ordinary selection check still requires a steady title offset from the list edge. The interrupted video check requires the settled divider and checks any detectable moving divider. Also run the Animation Testing `divider-visible-reversing` check below: the moving divider must remain opaque.

### Reselection in a scrolled list

Start from the landscape Chat list with nothing selected and the list at the top. The check selects Sam Rivera, scrolls Jamie Chen under the navigation bar, then taps Sam Rivera twice in one batch: once to deselect it and again 0.15 seconds later while the tiled sidebar opens.

```sh
python3 tests/verify.py --device "$SIM_USE_DEVICE" --scrolled-reselection --record
```

The second tap must reopen Sam Rivera, not the row above it. Review the recording: the highlighted row must stay below the navigation bar.

### Reversal with Select and the incoming title

Use the inner display in landscape-left with light appearance and default text size. Start from the Chat list at the top with the sidebar closed and nothing selected. Drag the list slowly from `200,340` to `200,170` over three seconds so Jamie Chen sits under the navigation bar, then select Jordan Park at `150,225` and let it settle. Record at 60 fps, deselect Jordan Park and tap Sam Rivera while the tiled sidebar opens. Repeat with waits of 0.15, 0.35 and 0.5 seconds between the taps.

```sh
sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --scale 0.5 --output reversal.mp4 &
sleep 1.5
sim-use ios batch --device "$SIM_USE_DEVICE" --step 'tap --point 200,225' --step 'sleep 0.35' --step 'tap --point 200,140'
sleep 3
kill -INT %1
python3 tests/verify_selection_video.py --reversal reversal.mp4
```

The outgoing title is longer than the incoming one, so the check treats any narrower title as covered. Select must keep its whole label and must not jump more than 12 pt in one frame. Before the fix, early reversals clipped Select at the column edge. Review the frames after the reversal starts: the selected row and Select must stay whole and the title must start right of the list.

## Gotchas

Verify in the recording that incoming and outgoing message bubbles are visibly inside the detail pane. If the detail appears to enlarge during selection or the title disappears early during deselection, record the failing frame and its timestamp.


### Title and sidebar button clearance during resizing

Use light appearance, default text size and Slow Animations on the inner Duo display in landscape-left. Close the sidebar, scroll to the top and select Sam Rivera. Once both titles are visible, record at 60 fps with `sim-use record-video`. Tap the right toolbar size button at `903,148`, wait six seconds, tap the same button again and wait six seconds before stopping. Review the recording frame by frame in both directions. The list title and its sidebar button should move together as the list leaves and returns. The detail title should slide with the detail without intersecting the sidebar button or disappearing at the handoff. The expanded detail should start at its own leading edge, with the sidebar button fully offscreen. Once restored, the list title and button should have the same gap as Home. Run `python3 tests/verify_detail_resize_video.py /tmp/expand-restore.mp4` on the original, unrotated capture. The check uses the third row’s highlight to track the pane boundary and verifies the positions of the visible titles and button. Save the recording and note any first failing timestamp.

Open `landscape-composer.png` from the Chat input journey after sending and rotating. On the Duo inner display with the keyboard hidden, measure the visible glass edges at its center. At 3× scale the capsule should be approximately 123 px tall with 84 px between its bottom and the screen bottom.

In `landscape-search-underlap.png`, check that the row behind the search field is softened by the translucent background and that its separator remains visible beside the field. To review the composer, open sample conversation 5 in portrait, paste and send the sentence `A long message for checking the translucent composer.` seven times as a single message, and rotate to landscape. Swipe from `650,180` to `650,595` to bring the bubble behind the empty composer. Capture a screenshot with `sim-use screenshot --device "$SIM_USE_DEVICE" --output landscape-composer-underlap.png`. The bubble color should show through the glass. Swipe upward until the end of the thread and confirm the entire last bubble clears the composer.

For search styling, use the same Chat input journey in light mode and review `landscape-search-underlap.png` with an empty search field. Check that UIKit places the search field in the list navigation toolbar and that it fits within the list pane.

In `portrait-search-underlap.png`, check that a conversation row is visible through the top search bar after scrolling. The Chat input journey also verifies that the filtered first row starts below the field.

Open sample conversation 5 on the Duo inner display in landscape with the software keyboard available and both panes visible. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --chat-keyboard-focus --settle 2`. In `keyboard-focus-search.png` and `keyboard-focus-composer.png`, only the focused bar should appear above the keyboard. The journey dismisses search between the two captures and checks that both bars return to their resting positions.

For scroll smoothness, open the Chat tab on the Duo inner display in portrait with default text size. Capture at 60 fps with `sim-use record-video --fps 60 --device "$SIM_USE_DEVICE" --output portrait-scroll.mp4`. Swipe from `200,775` to `200,235` over 0.65 s, wait a second, then swipe back over 0.65 s. Open sample conversation 1 and swipe from `200,245` to `200,535` over 0.45 s. Review the recording through each drag and the settling bounce. Rows and bubbles should move continuously without snapping while the search and composer bars stay fixed. Retain `portrait-scroll.mp4` as evidence.

To check inherited tint, temporarily set `window.tintColor = .systemPurple` in `SceneDelegate` for a local simulator build. Open sample conversation 5 with both panes visible, focus the composer and enter text. Capture a screenshot with `sim-use screenshot` while the selected row, an outgoing bubble and Send are visible. All three backgrounds should match the full-opacity purple tint. The selected row and outgoing bubble text should be white. Tap a different row and confirm the previous row returns to the default text color. Received bubbles should keep their neutral fill and default text color. Restore the temporary tint after capturing the screenshot.

For Send sizing, open Alex Morgan on the Duo inner display in portrait at the default `large` text size. Enter `Size check` and capture the composer with `sim-use screenshot` and its accessibility frames with `sim-use describe-ui --json --no-raw`. Repeat at `accessibility-extra-extra-extra-large`. The Message field should grow, and Send should stay centered vertically with a 44 × 44 pt frame and a 38 × 28 pt visible blue capsule. At 3× scale the capsule should occupy about 114 × 84 pixels in both screenshots. Restore the original text size after capturing both states.

### Initial detail rendering

Also test with the tiled Home/Chat sidebar visible, matching the reported first-selection regression. Enable Simulator Slow Animations, start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output initial-detail-sidebar.mp4`, then tap Alex Morgan. Wait for the sidebar to finish closing. Review consecutive frames from the first visible detail through the settled split view: every visible bubble, including those near the title, must enter horizontally at its final vertical position. No bubble may descend from above, and the newest bubble must remain above the composer. Repeat after deselecting Alex Morgan to reopen the tiled sidebar, then selecting Jamie Chen. Retain the recording and first-visible, intermediate and settled frames. Restore the original Slow Animations setting. For the reopening regression, open Alex Morgan at the newest message, tap the selected first row at `150,125` to close it, and wait six seconds for the tiled sidebar to settle. Start a fresh 60 fps recording, tap Jamie Chen by label, and wait at least seven seconds before stopping. Run `python3 tests/verify_initial_detail_video.py reopen.mp4`. The check follows the upper outgoing bubble relative to the moving pane divider and requires its vertical bounds to match the settled frame, including after UIKit reuses cells during entry. A settled screenshot alone cannot detect this failure. Keep the first failing timestamp and the original recording.

On the inner iPhone Duo display in landscape-left at default text size, open the Chat list with the sidebar closed. Record at 60 fps with sim-use record-video, then select Avery Brooks. Swipe down in the detail pane toward older messages, then select Taylor Reed. Inspect individual frames from the first visible bubbles through each transition. The newest bubble must start alongside the composer and stay in place vertically. Older bubbles must not flash in that position. Retain the selection recording.

### Detail at the hinge

On the iPhone Duo simulator, unfold to landscape-left, close the tiled sidebar, and select Avery Brooks. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --folded-detail --record`. The journey scrolls back in the conversation and checks that “They make their own iced tea, too.” stays within 24 pt of its original distance from the composer while resizing and folding. It folds from the split and expanded states, switches in both directions while folded, and verifies that the layout can still be restored after unfolding. Review the recording for the divider aligning with the hinge in split view. When folding from expanded view, only the detail should remain visible, with its title and composer inside the display. Keep the recording and the folded screenshots.

### Navigation background during expansion and collapse

On the unfolded iPhone Duo in light appearance and landscape-left at default text size, select Alex Morgan with the sidebar closed. Leave the conversation at its newest message. Start `sim-use record-video --fps 60 --scale 1` and use `sim-use ios batch` with `tap --point 903,148`, `sleep 0.8`, `tap --point 903,148`, and `sleep 0.8`. Inspect the navigation title area frame by frame during both transitions. The fade must cover the detail pane at its visible width. The blue bubble passing behind the title must fade continuously, with no frame where the background abruptly narrows or a hard vertical edge appears. Keep the recording and a frame from each direction.

### Rotation with an open conversation

On the open iPhone Duo inner display in portrait, select Chat, open Jamie Chen, and swipe from `330,260` to `330,460` over 0.55 s. Start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output detail-rotation.mp4`. Rotate with `sim-use ios rotate --device "$SIM_USE_DEVICE" landscape-left`, wait for the split view to settle, then rotate back with `sim-use ios rotate --device "$SIM_USE_DEVICE" portrait`. At the default blue tint, run `python3 tests/verify.py --detail-rotation-video detail-rotation.mp4` to check for frames without outgoing bubbles. Inspect the frames around both rotations. The bubbles must remain visible as the layout changes, with no empty pane or delayed second transition. Landscape must show the selected conversation and its Expand Conversation button. Portrait must show the same conversation with Back and no conversation list. Retain the recording and accessibility outlines from both settled orientations.

### Push and pop transitions

On the open iPhone Duo inner display in portrait at default text size, start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output portrait-push.mp4` while Home is open. Tap Item 1, then Back. Tap Chat and open Avery Brooks. Swipe from `330,250` to `330,720` over 0.32 s, tap Open Meeting Place, then tap Back twice. Review each push and pop frame by frame. The Home detail must grow from the tapped row and shrink back to it. The Chat conversation and Meeting Place must slide in from the trailing edge and slide back out, with no frame where they grow from or shrink to the tapped row or bubble. The original list position must be restored. `python3 tests/verify.py` rejects zoom transitions in Chat sources.

Rotate to landscape-left, close the sidebar if visible, and open Avery Brooks. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --detail-push --record --settle 2`. In the recording, Meeting Place must slide in without zoom, stay within the detail pane, and the conversation list must remain visible. Retain both recordings.

### Home detail opacity during zoom

On the open iPhone Duo inner display in landscape-left with Home visible, record at 60 fps using `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output home-detail-zoom.mp4`. Tap Item 1, capture a screenshot once its detail has settled, then tap Back. Inspect the zoom in both directions. Light and dark appearance must both use the system background across the detail surface. Home rows may be visible outside the growing or shrinking surface, and must never show through its interior. Keep the recordings and the settled detail screenshots.

### Conversation title fade color

With the detail background temporarily set to green, open Casey Patel on the iPhone Duo inner display in landscape-left. Tap Expand Conversation and capture `sim-use screenshot --device "$SIM_USE_DEVICE" --output detail-title-tint.png`. In the expanded screenshot the blank area around `400,30` pt must match the green background farther down the pane, while bubbles behind the title fade into that green. Retain the screenshot.

## Continuous detail scrolling

Open the iPhone Duo inner display in landscape-left. Open Chat and select Avery Brooks. Wait until the most recent message is visible and keep the divider still. Use a settled split width between 280 and 400 pt.

Start a 60 fps recording in another terminal with `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output detail-scroll.mp4`. Then drive the detail pane with the following batch and stop the recording with Control-C.

```sh
sim-use ios batch --device "$SIM_USE_DEVICE" \
  --step 'swipe 650,190 650,540 --duration 0.75' \
  --step 'sleep 0.45' \
  --step 'swipe 650,190 650,540 --duration 0.75' \
  --step 'sleep 0.45' \
  --step 'swipe 650,540 650,190 --duration 0.75' \
  --step 'sleep 3'
```

Review consecutive frames as older messages first appear and as the scroll direction reverses. Pass if visible bubbles move together with the gesture, retain their spacing as new bubbles enter, and the title and composer remain stationary. Normal overscroll at the ends is expected. Check that the right-edge scrollbar follows the drag in both directions and fades after scrolling settles. Keep the recording through the fade.

## Oldest-message bounce

On the iPhone Duo inner display in landscape-left, open Avery Brooks in split view. Swipe down in the detail pane until “Welcome to Avery Brooks.” is visible just below the title and the scroll has settled. Start a recording with `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output oldest-message-bounce.mp4`. Run the following and stop the recording with Control-C.

```sh
sim-use ios batch --device "$SIM_USE_DEVICE" \
  --step 'swipe 650,180 650,510 --duration 0.8 --delta 4' \
  --step 'sleep 1'
```

Review the frames from the pull through the release. Pass if the first bubble moves below its resting position during the pull, then returns to that position continuously without snapping to the edge and pulling away again. The title and composer stay in place. Keep the recording of the pull and the full return.

## Sending bubble motion

Use the open Duo inner display, default text size and light appearance. In landscape, select Sam Rivera and stay at the newest message. Tap Message and enter `Hello`. Keep the software keyboard in its current state. Start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output send-bubbles.mp4`, tap Send, wait until the animation settles, and stop the recording with Control-C. Repeat in portrait and with a three-line draft (Return between lines). Repeat one send after scrolling into older history. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --chat-inputs --record --settle 5` from the portrait conversation list for multiline send from history, latest-message visibility, rotation, and two consecutive sends at the end that check each message appears once and the previous bubble moves by the new bubble height plus spacing.

Review consecutive frames around Send, comparing the supplied native Messages reference. Pass if the new bubble starts at the composer slightly larger than its final size and shrinks uniformly while rising toward the outgoing position. Its background and text must move together, with the same width-to-height ratio and rounded shape in every unobscured intermediate frame; it must never stretch into a wide flattened oval. Existing visible bubbles must start at their previous positions and move upward together, preserving their spacing, in the same animation. There must be no immediate row-height jump followed by a second scroll. The new bubble must settle above the composer, the draft must clear, and the keyboard must stay in place. A multiline draft must keep its line breaks and collapse the composer to one line. Sending from history must reach the new message. Repeat with Simulator Slow Animations enabled and restore the original setting afterward. Retain both recordings, the last pre-send frame, at least three intermediate frames, and the settled frame. Visual comparison is required because settled accessibility frames cannot establish the bubble's path or text distortion.

For a send-animation refactor, capture `Test` with the same conversation, layout, keyboard state, and Slow Animations setting before and after the change. Align the recordings at the first moving frame and review consecutive frames through settling. Keep the input-origin path, uniform 1.15-to-1 scale, existing-bubble spacing, and 0.5-second spring timing. In particular, an inserted bubble must stay opaque rather than use UIKit's default insertion fade. Retain both original recordings and intermediate frames.

For the automatic overlap check, use default text size, blue tint, and Slow Animations off. In the `--chat-inputs` recording, locate the first landscape Send (`Newest bubble motion check`), immediately after rotation. Choose `--start` at the last frame before that send begins and run `python3 tests/verify_send_video.py transitions.mp4 --start <seconds>`. The one-second check must include the bubble entering; it rejects a connected blue region that could only come from the new one-line bubble overlapping its two-line predecessor. Keep the recording and the printed timestamp if it fails. This covers the fractional scroll-offset rounding after rotation as well as the final spacing assertions.

### Right edge during the Send spring

On the unfolded Duo in landscape-left, use light appearance, default text size and blue tint. Open Alex Morgan at the newest message, tap Message and type `Test`. Record with `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --output send-right-edge.mp4`, tap Send, and keep recording through the settled result (at least six seconds with Slow Animations). Inspect consecutive frames as the bubble reaches its trailing position, rebounds to the right and returns. Pass if the full rounded right edge remains visible throughout, including outside the collection view's safe-area edge, while the bubble stays inside the conversation pane and clear of the vertical toolbar. Do not remove the bounce to pass the check.

Run `python3 tests/verify_send_video.py send-right-edge.mp4 --right-edge --start <approach-time> --duration <through-settling>`. Choose the start as the complete bubble first approaches its final right edge and include settled frames at the end. For example, a recording with one second before Send and Slow Animations may use `--start 4 --duration 2.5`; use the observed timing in your recording. The check requires visible overshoot beyond the settled edge and rejects a flattened edge. Repeat after tapping Expand Conversation, and repeat visually in portrait. Retain the complete recordings, the maximum-overshoot frame and the settled frame. The pane must still clip messages during expansion and navigation. Restore any Simulator setting you changed.

## Bubble context menu

### Folding with a menu open

Start on Home on the unfolded Duo inner display in landscape, at the default text
size and blue tint. Run:

```sh
python3 tests/verify.py --device "$SIM_USE_DEVICE" --folded-message-menu --record \
  --settle 1 --output /tmp/folded-message-menu
```

The check opens Alex Morgan, long-presses “Want to stop by the bookstore afterward?”,
folds to 130°, dismisses the menu, opens it again while half-open, then unfolds.
It requires the menu to remain open, stay below the original message and inside
the detail pane, and preserve the message identity when UIKit exposes its preview.
It samples the outgoing preview's trailing edge to reject the old white or gray
strip outside a clipped bubble. Keep both `fold-menu-*.png` screenshots, the JSON
outlines and `transitions.mp4`.

Repeat in light and dark appearance. Review consecutive recorded frames through
both hinge changes: the same bubble must retain all its text and rounded corners,
with no dimmed copy behind it, and Copy and Delete must remain attached below it.
During dismissal after a hinge change, the preview must fade to the live bubble's current wrapping,
without flashing an empty preview or switching sizes in one frame. With Slow
Animations enabled, use `--settle 5` and restore the previous setting afterwards.
Also check an
incoming bubble and a two-line bubble using `sim-use long-press --label <message>`.

If accessibility targeting is unavailable, the unscrolled 951 × 669 pt landscape
steps are: Chat at `(92,147)`, Alex at `(500,116)`, then the outgoing bubble at
`(740,263)`. Use `sim-use tap --point x,y --coordinate-space ui`,
`sim-use long-press --point 740,263 --coordinate-space ui`, and
`sim-use ios fold half` / `sim-use ios fold open`, always with `--device`.

Only `ChatMessageMenuPreview.swift` may crop a snapshot for this menu. The source
rules still reject snapshots in pane controllers; run
`python3 -m unittest discover -s tests -p 'test_message_menu_source_rules.py'`.

### Copy, delete and appearance

With bottom tabs, launch the app on Home in portrait. Run `python3 tests/verify.py --device "$SIM_USE_DEVICE" --message-menu`. The journey opens a conversation, records a long-press on a bubble in the lower half of the screen as `message-menu-press.mp4`, and compares the dark text pixels in each frame before the menu dims the screen with the resting bubble: more than 1.35 times as many means the live text shows under the scaled preview. It also long-presses “Will do. See you Saturday!”, which the menu moves up, records the dismissal as `message-menu-dismissal.mp4`, and counts the rows containing text between the lifted and resting positions: more than 1.35 times the settled count means the live bubble faded in below the returning preview. It then checks that Copy precedes Delete and that the menu opens below the bubble, copies the text and compares it with `xcrun simctl pbpaste`, deletes the latest bubble, and expects the previous message directly above the composer and in the conversation row preview. In split view, long-press a bubble with `sim-use long-press --label <message>` and check that only that bubble lifts inside the detail pane. Also long-press the latest bubble there: it should move up to make room for the menu below it. The journey compares the lifted incoming bubble with its resting color in light appearance. In dark appearance, capture the same long-press with `sim-use screenshot`: the lifted incoming bubble should be lighter than the resting bubbles, about `#39393d` against `#262629`.

## Conversation title and contact details

### Search follows the conversation list

On the unfolded Duo in landscape-left, close the sidebar and open Jamie Chen.
Record with `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --quality 100 --output /tmp/search-follow.mp4`.
Use `sim-use tap --device "$SIM_USE_DEVICE" --x 903 --y 148` to expand,
wait for the animation to settle, then tap the same point to restore.
Tap the title capsule at `495,48` to open the contact, wait for it to settle,
then tap Close at `590,48`. Stop recording after the list returns.
Repeat with Slow Animations enabled and restore the previous setting afterward.
Review consecutive frames around all four taps. The search capsule must translate
left with the conversation rows as the list leaves, and right with the rows as it
returns, keeping its width and vertical position. It must not stay behind, fade in
at its final position, or jump at the end. Capture the original recording, a frame
before each tap, intermediate frames showing the search capsule and selected row,
and settled frames. Also open the contact from expanded detail and close it:
the list and search must remain offscreen until Show Conversations is tapped.
From split detail, the list and search must move while the contact enters or leaves,
within the same animation. Reject an opening or closing that runs in two stages.

Start at the unselected Chat list on the unfolded Duo inner display in landscape-left, with the
tiled sidebar hidden, at the default text size. Run:

```sh
python3 tests/verify.py --device "$SIM_USE_DEVICE" --contact-details --output /tmp/contact-details
```

The check opens Alex Morgan and requires the detail title to be one button, not a heading, tall
enough for the glass capsule and wide enough for the avatar beside the name. It taps the capsule and
requires the contact card in a column to the right of the conversation: the name as a heading,
Call, FaceTime and Mail in one row, Close, the mobile number and the first switches. While the
contact is shown, Edit, Expand Conversation and Show Conversations must be absent and every message
must lie between the screen's leading edge and the card, and the gap between the outgoing text and the card must match the received text's distance from the leading edge within 2 pt, so the bubbles keep Messages' 20 pt margin beside the contact. Close must restore the conversation list,
the capsule and Expand Conversation. The check reopens the contact from the capsule and taps the
capsule again, which must close it the same way. The check then taps Expand Conversation, opens the contact from
the expanded detail and repeats the same checks, so the expansion ends instead of pushing the
conversation off the leading edge. Closing that contact with the capsule must keep the conversation expanded, with
Show Conversations and no Conversations heading; the check then restores the split view. It then rotates to portrait, opens the contact
from the full-width conversation in a full-height trailing inspector and closes it, and rotates back to landscape. Narrow cover displays retain the sheet.

Opening the contact from the expanded conversation must only narrow the conversation from its
trailing edge, and closing it must only widen it again. Record opening in light appearance, from
the same starting point:

1. Open Jamie Chen and tap Expand Conversation.
2. Start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --quality 100 --output /tmp/contact-expanded.mp4`.
3. After about 1.5 seconds, tap the Jamie Chen title capsule. Wait 2 seconds and stop the recording.
4. Run `python3 tests/verify_contact_video.py /tmp/contact-expanded.mp4`.

For closing, open Jamie Chen, tap Expand Conversation and the title capsule, start the recording,
tap Close after about 1.5 seconds, wait 2 seconds, stop, and run
`python3 tests/verify_contact_video.py --closing /tmp/contact-expanded-close.mp4`.

Each check passes when the title capsule's avatar and the received bubbles' leading edge stay within
2 pt of their first position in every frame and the contact picture appears, or with `--closing` disappears, in the recording. The
contact picture must also pass through at least four intermediate positions, so the contact slides
rather than snapping, and the outgoing bubbles' trailing edge must move only toward its settled
position while the contact is visible, so the conversation narrows (or widens) with the contact
instead of widening first or jumping when the slide ends. Repeat both recordings with Slow Animations enabled, waiting 8 seconds before
stopping; the slide must then take several seconds. Keep
the recording quality at 100: lower bitrates smear text horizontally in some frames. Review the
frames around the tap as well; the contact must slide in or out whole, with its rows and
background intact, while the bubbles reflow, with no frame in which the title or messages slide left.

Review `contact-title.png`, `contact-inspector.png`, `contact-inspector-expanded.png` and
`contact-portrait-inspector.png` in light and dark
appearance. The capsule should show the round avatar, the name and a small chevron on Liquid Glass,
vertically centered with the Conversations title and the sidebar button. The contact card should
match the Messages layout: large avatar, bold name, three round glass buttons and inset grouped
rows, with no Info / Backgrounds / Photos / Links picker. The simulator checks compare the
vertical centers of the list title and the capsule, because the capsule is taller than a text title.

For a recording of Jamie Chen opening and closing the contact from split detail, run
`python3 tests/verify_contact_list_video.py /tmp/contact-list.mp4`. It checks that the
selected row moves through intermediate positions in both directions while the contact
moves at the same time. A recording with two separate stages must fail this check.
Review the search bar in that same recording; its glass and field must travel with the list.

### Divider after resizing and contacts

On the unfolded Duo in landscape-left at default text size, choose Chat, open Alex Morgan,
and let the split conversation settle with the sidebar hidden and the list at the top.
Run:

```sh
python3 tests/verify.py --device "$SIM_USE_DEVICE" --divider-after-contact --record --output /tmp/divider-contact
```

The check repeats the reported sequence three times: open the tiled sidebar, select Alex Morgan,
expand and restore the conversation, then open and close the contact by tapping its title.
It checks a full-height divider in nine settled screenshots, including after each contact closes,
then scrolls the list and checks a tenth screenshot before scrolling back to the top.
Review `transitions.mp4` and consecutive frames through the contact transitions: the line must
stay flush with the list edge as it leaves and returns, with no stray line at the window's leading
edge. Keep the recording and screenshots. Repeat in dark appearance and with Slow Animations;
use `--settle 6` for Slow Animations and restore the original settings afterwards.

Before the fix, this sequence removed the divider's cross-hierarchy horizontal constraint while
UIKit reparented the list. The line remained visible but moved to x=0, and the screenshot check
failed after the contact closed. The divider and its constraints now belong to the list's
non-scrolling column, so scrolling the list also leaves the full-height line stationary.

`python3 -m unittest discover -s tests -p 'test_conversation_divider.py'` checks captured
31-pixel-wide strips around the divider: the reproduced missing line must fail, while the
visible line beside an active scrollbar must pass. The pixel check samples the background
10 pt away from the line to avoid mistaking the nearby scrollbar for its background.

### Divider visibility

On the unfolded Duo in landscape-left at default text size, launch the app, choose Chat
and open Alex Morgan. Record at 60 fps with `sim-use record-video --device "$SIM_USE_DEVICE"
--fps 60 --quality 100 --output /tmp/divider-visibility.mp4`.
Run `sim-use ios batch --device "$SIM_USE_DEVICE" --step "tap --x 150 --y 116"
--step "sleep 0.12" --step "tap --x 430 --y 291" --step "sleep 2"` to reverse
the opening tiled sidebar by choosing Sam Rivera. Verify the final title is Sam Rivera,
then stop the recording with Ctrl-C.
Also close and reopen a conversation after the sidebar has fully settled, and expand
and restore the detail. Repeat with Slow Animations, waiting eight seconds for each
settled state, then restore the original setting.

Pass when the divider stays opaque and flush with the list's trailing edge while that
edge is onscreen, including during reversal. It must reach the top and bottom, and
leave with the pane rather than fade separately. Review consecutive frames and retain
the recordings, moving frames and settled screenshots in both light and dark appearance.
For each settled split screenshot without contacts, run
`python3 tests/verify.py --conversation-divider-screenshots /tmp/divider-split.png`.
The pixel check requires a continuous line and rejects the reported missing-divider image.

Run `python3 tests/animation/run.py --device "$SIM_USE_DEVICE" --scenario reselect-during-close
--record --output /tmp/divider-reversing` and repeat with `--scenario close-then-reopen`.
The `divider-visible-reversing` and `divider-visible-reopening` checks require at least
99% opacity throughout their measured transitions, and the settled reselection requires
a visible divider. Use `--time-scale 10` when Slow Animations is enabled.

### Divider drag limits

On the fully open Duo in landscape-left at default text size, open Avery Brooks in split Chat.
Note the initial grip position and swipe from its center to `645,335` to start at the maximum
width (475.5 pt). With `SIM_USE_DEVICE` exported, record both releases:

```sh
delay=0.65
sim-use record-video --fps 60 --output /tmp/limits.mp4 & recorder=$!
sleep 1
sim-use ios batch --step 'swipe 475,335 772,335 --duration 1.1 --delta 5 --post-delay 0.3' \
  --step "sleep $delay" --step 'swipe 475,335 65,335 --duration 1.3 --delta 5 --post-delay 0.3' \
  --step "sleep $delay"
kill -INT "$recorder"; wait "$recorder"
python3 tests/verify_divider_drag_video.py /tmp/limits.mp4
```

Swipe from `280,335` to `535,335` to reset to maximum. Repeat with Slow Animations enabled,
`delay=3`, a separate recording and `--slow` on the video check. Keep both videos. The grip
and line must move together with increasing resistance beyond each limit and ease back to
475.5 or 280 pt without crossing it. Review consecutive frames: both panes resize and messages
reflow while the outside edges and right toolbar stay still.

Reset to maximum again. Still in Slow Animations, interrupt the return:

```sh
sim-use record-video --fps 60 --output /tmp/regrab.mp4 & recorder=$!
sleep 1
sim-use ios batch --step 'swipe 475,335 772,335 --duration 0.8 --delta 5 --post-delay 0' \
  --step 'sleep 0.22' --step 'swipe 546,335 345,335 --duration 0.6 --delta 5 --post-delay 0'
sleep 3
kill -INT "$recorder"; wait "$recorder"
python3 tests/verify_divider_drag_video.py /tmp/regrab.mp4 --regrab
```

The second drag must pick up the moving grip without jumping to the previous limit. Turn off
Slow Animations, relaunch, reopen Avery Brooks and capture a screenshot. The grip must remain
within 1 pt of the recorded final width. Drag from there to the original width and confirm the
divider follows immediately.

### Repeated divider drags

On an unfolded, landscape-left Duo at default text size, open Jamie Chen in dark appearance
or Avery Brooks in light appearance.
Note the original width and drag the grip to the maximum (475.5 pt). The last drag below
starts 20 pt inside the detail so it uses the extended hit area rather than the native grip.

```sh
delay=0.72
sim-use record-video --fps 60 --output /tmp/repeated.mp4 & recorder=$!
sleep 1
sim-use ios batch \
  --step 'swipe 475,335 845,335 --duration 0.8 --delta 5 --post-delay 0' --step "sleep $delay" \
  --step 'swipe 475,335 90,335 --duration 0.68 --delta 5 --post-delay 0' --step "sleep $delay" \
  --step 'swipe 280,335 25,335 --duration 0.68 --delta 5 --post-delay 0' --step "sleep $delay" \
  --step 'swipe 300,335 915,335 --duration 1.1 --delta 5 --post-delay 0' --step "sleep $delay"
sleep 0.5
kill -INT "$recorder"; wait "$recorder"
python3 tests/verify_divider_drag_video.py /tmp/repeated.mp4 --repeat
```

Repeat with Slow Animations, `delay=3.1`, a separate recording and `--slow` on the video check.
Keep both videos and review the releases: the list must neither cover the conversation nor
disappear. The title must stay beside the divider and the latest outgoing bubble must not dim.
The avatar's leading edge must stay 26 ± 2 pt from the divider through both returns and
the interrupted return in the preceding procedure. Check the name and chevron move with the
avatar, with no second slide as the title returns to its native host.
Turn off Slow Animations, relaunch and reopen Jamie Chen. Save a screenshot and `sim-use ui`
outline with the list still at half width and the title and composer to its right. Restore
the original width.

### Divider grip

On the unfolded Duo in landscape-left at default text size, with Home and the tiled sidebar
visible and the list at its default width, run:

```sh
python3 tests/verify.py --device "$SIM_USE_DEVICE" --divider-handle --record --output /tmp/divider-grip
```

The check opens Avery Brooks and requires a grip at least 4 pt wide on at least 90% of the 31 rows
around the divider's vertical center. It drags the grip 70 pt to the right and requires the list to
widen by at least 40 pt, with the composer keeping its original distance from the divider. Closing
and reopening the conversation, and expanding and restoring it, must keep that width. The grip must
be absent in expanded detail and return after restoring. In selection mode, the check drags the
grip and both sides of its hit area, verifies the count stays beside the divider and checks
the restored conversation uses the new width. The check then drags the divider back to its
original rendered pixel, because UIKit and the app both remember the width across launches.
Repeat in dark appearance.

Also start with the list alone, the sidebar closed and the saved width at 399 pt. Record with
`sim-use record-video --fps 60 --output /tmp/selection-divider.mp4`. Tap Select, check Alex
Morgan and Jamie Chen, then run `sim-use swipe 399,335 140,335 --duration 0.8 --delta 5`.
Wait for the grip to return to 280 pt. Drag from `300,335` to `430,335` and note the new
row width in `sim-use ui`. The count must stay at two, centered beside the moving divider.
Tap Done and open Alex Morgan. The list must first fill the available width, then return
to the measured width within 1 pt. Keep the recording and outlines, repeat with Slow Animations
waiting for each transition to finish, and restore the starting width and animation speed.

Review `transitions.mp4` at normal speed and with Slow Animations: the grip follows the finger with
the divider, and the bubbles reflow as the detail narrows or widens. Neither may jump when the drag
ends. While a conversation opens or closes, the grip stays drawn on the moving divider: it appears
with the divider at the start of the slide, travels with it and leaves with it at the screen edge.
The same holds when the contact opens or closes in split view: the list and divider slide off the
leading edge and back, and the grip goes and returns with them. It is absent while the detail
expands or restores and fades back in once the panes settle.

The grip is drawn in two halves, one clipped to each pane, so each half moves with its pane's own
animation. The `close-then-reopen`, `reselect-during-close` and `contact-title` Animation Testing
scenarios check both halves: `grip-visible-closing`, `grip-visible-reopening`,
`grip-visible-reversing` and `grip-visible-contact-*`, and `grip-follows-divider-*` and
`grip-on-divider-line-*`, which keep the halves' capsules and the divider line centered on each
other within 1 pt. Run them at normal speed and with
`--time-scale 10 --expect-slow-animations enabled`. On the build without this behavior, the grip
disappeared on deselection and appeared only after the conversation finished opening, and also
disappeared while the contact opened and appeared only after it closed.

UIKit's column separator has no thickness or grip on this runtime, so the app draws the line and the
grip. Without them, the same check fails on the first screenshot, and widening past 42% was blocked.
`python3 -m unittest discover -s tests -p 'test_conversation_divider.py'` checks the grip detector
on synthetic light and dark frames, including a divider without a grip.

### Search position while deselecting

On the unfolded Duo in landscape-left, with the sidebar hidden, select Jamie Chen.
Record `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --quality 100 --output /tmp/search-deselect.mp4`.
Tap the selected row at `130,205` with `sim-use tap`, wait for the tiled sidebar to
settle, and stop recording. Repeat with the sidebar button at `44,48`, and with
Slow Animations enabled. Review consecutive frames of the search field and list
rows: both translate smoothly; the field may resize and recenter continuously as
the list widens, but must not jump at the start or completion. Capture the raw
recording and the last pre-tap frame, intermediate frames and final frame.
Restore the original Slow Animations setting after capturing the evidence.

### Search stays drawn while the sidebar reverses

On the unfolded Duo in landscape-left and light appearance, show the Chat list
with the tiled sidebar visible, no conversation selected and an empty search.
Start `sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --quality 100 --output /tmp/search-reversal.mp4`,
wait two seconds, then tap Alex Morgan at `300,125` sixteen times, 0.3 seconds
apart, so each tap selects or deselects it while the previous transition is
still moving:

```sh
sim-use ios batch --device "$SIM_USE_DEVICE" $(for i in $(seq 16); do printf -- '--step "tap --x 300 --y 125" --step "sleep 0.3" '; done | xargs)
```

Wait six seconds after the last tap before stopping the recorder, so the final
transition completes. Run `python3 tests/verify_search_video.py /tmp/search-reversal.mp4`.
Every frame must draw the search field's magnifier inside the list column, and
no single frame may move the field more than 30 pt away from both neighbors and
back. Repeat ten times at normal speed, and with Slow Animations enabled at 0.4,
0.7 and 1.1 second intervals with fourteen taps, waiting the longer completion.
Keep the recordings of any failing frames, and restore the original Slow
Animations setting afterward.

### Title follows the conversation while opening contacts

On the unfolded Duo in landscape-left, light appearance and default text size,
select Jamie Chen with the sidebar hidden. Record at 60 fps and quality 100 with
`sim-use record-video`. Tap the title capsule at `495,48`, wait two seconds, then
tap the capsule at its new position `80,48` to close the contact. Wait two seconds
before stopping. For the normal-speed run, start this recorder:

```sh
sim-use record-video --device "$SIM_USE_DEVICE" --fps 60 --quality 100 --output /tmp/contact-title.mp4
```

In another terminal, run:

```sh
sim-use ios batch --device "$SIM_USE_DEVICE" --step "tap --x 495 --y 48" --step "sleep 2" --step "tap --x 80 --y 48" --step "sleep 2"
```

Wait another three seconds after the batch returns, then stop the recorder with
Ctrl-C. Repeat with Slow Animations, waiting eight seconds after each tap.
Also repeat from expanded detail: tap Expand at `903,148` before recording, then
tap the capsule at `80,48` for both opening and closing.

Run `python3 tests/verify_contact_title_video.py /tmp/contact-title.mp4`. The title
avatar must keep the same horizontal gap from the received bubbles throughout
both slides. Review consecutive frames as well: the whole glass capsule, avatar
and name must move together with the conversation, without disappearing, wobbling
or drifting after the pane stops. Keep the original recordings and before, moving
and settled frames. Restore Slow Animations afterward.

### Outgoing edge while closing the split contact

On the unfolded Duo in landscape-left, light appearance, open Alex Morgan from the
Chat list. Tap the title capsule to show the contact. Start a 60 fps, quality 100
`sim-use record-video` recording, wait one second, tap the title capsule at (80, 48),
wait three seconds and stop recording. Run:

```sh
python3 tests/verify_contact_video.py /tmp/contact-close.mp4 --closing --split
```

Repeat with Slow Animations, waiting eight seconds after each tap. The outgoing
edge must move steadily right, without a leftward retreat greater than 2 pt, while
the contact slides away. Review consecutive frames at the first moving frame;
received bubbles and the composer must move with the pane. Keep both recordings.
The reported recording before the fix retreats from x=526 to x=466 (60 pt).
Also record opening and run the same check with `--split` without `--closing`.
Run `verify_contact_title_video.py` separately to measure the title against incoming
bubbles; a title failure is independent of the outgoing-edge result.

For subtle title movement, compare the avatar with the solid received-bubble edge,
not pale H.264 fringes left at a previous position. The captured compression fixture
is checked by `python3 -m unittest discover -s tests -p 'test_contact_title_video.py'`.
The supplied 21:04:43 screen recording, from 2.5 to 37.5 seconds, keeps the measured
horizontal gap within 3 pt across 2,101 frames when measured from the solid core;
its avatar spans y=30…65 throughout. The original edge detector reports 1 pt on
that recording; the difference depends on the antialiased edge threshold.
Normal-speed simulator recordings can have large compression fringes even at quality
100. Inspect the actual frame whenever a drift is reported, and do not infer an app
animation defect from a fringe. Image-only measurements cannot resolve the subpixel native-host handoff. Use the
coordinate checks below for that regression.

A direct BGRA capture of split contact opening and closing kept the title gap within
1 pt in all 21 captured frames (the 42-frame checker result repeats each source
frame). Capture from selected Alex Morgan in landscape-left, light appearance:

```sh
sim-use stream-video --device "$SIM_USE_DEVICE" --format bgra --fps 30 --scale 0.5 > /tmp/contact-title.bgra
```

While it runs, use `sim-use ios batch` to tap (495, 48), wait 2 seconds, tap
(80, 48), and wait 2 seconds. Stop the stream with SIGINT. On the open Duo this
half-scale capture is 1003 × 1426 BGRA. Convert without temporal compression:

```sh
ffmpeg -f rawvideo -pixel_format bgra -video_size 1003x1426 -framerate 30 \
  -i /tmp/contact-title.bgra -c:v ffv1 /tmp/contact-title-raw.mkv
python3 tests/verify_contact_title_video.py /tmp/contact-title-raw.mkv --tolerance 1
```

Review the actual captured frames too. Raw output has no timestamps; the assigned
30 fps is only for decoding, so this check measures relative position, not motion
duration or smoothness. GIF recording internally transcodes H.264 and does not
remove its existing fringes. The MJPEG mode cannot capture the Duo's inner display.

### Subpixel title settling

Run the `contact-title` and `contact-title-expanded`
[Animation Testing scenarios](../../../../tests/animation/README.md#contact-title-host-restoration).
They compare the live capsule and its content with the pane at 0.15 pt tolerance
and require the alignment driver to finish in both contact states. Capture normal
and Slow Animations recordings and review consecutive frames around the driver's
handoff to the native title host. The native host must match the displayed title
within a quarter of a physical pixel before correction ends; low per-frame motion
alone is insufficient under Slow Animations.


## Divider follows the conversation pane while deselecting

Keep the divider in the list column, outside its scrolling content, attached to
that column's trailing edge. During deselection the list reserves the vertical
toolbar's width while the column and detail continue to the screen edge. Attaching
the divider to the inset list instead makes it lag the detail by up to 84 pt.
The divider may pass behind the vertical toolbar as the detail leaves.

Record `close-then-reopen` at normal speed and with Slow Animations (`--time-scale
10` for Slow). Evaluate each trace with `tests/animation/divider-motion.suite.json`
using the Animation Testing CLI. Both closing and reopening require the divider's
right edge to equal the detail's left edge within 1 pt. The native test also
requires its last visible closing sample to reach within 1 pt of the screen edge. Keep the scenario's original
checks and the supplemental Select checks active. Review consecutive video frames,
including the point at which the divider passes the vertical toolbar. Check row-tap
and sidebar-button deselection. Recheck `--divider-after-contact --record` for
resizing, contact inspector reparenting and stationary scrolling. Settled snapshots
must remain unchanged.


## Conversation size control in the vertical toolbar

Keep the outer Chat navigation controller's bar container automatic so UIKit
integrates its action with the window's vertical toolbar. The split columns keep
local title bars; only the detail navigation controller changes to automatic for
a pushed destination and returns to local on Back. Making the outer controller
local draws Expand/Show Conversations beside the title instead of in the toolbar.

Run `python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --orientation landscape
--only VerticalToolbarUITests` in light and dark. The test opens, expands, restores,
opens/closes a contact, deselects and reopens. Both controls must be inside the
rightmost 84 pt and centered 120–180 pt below the window top, stay at the same
position within 1 pt across expansion/restoration, and disappear with the contact
or deselection. Chat must not retain Home's Add action. The existing Meeting Place
snapshot test also checks the size control after Back. Record `expand-restore`
and review the video for a stationary vertical control while the live panes move.
The existing references already show the intended vertical controls; retain
them and the original comparison precision when fixing this regression. The
explicit position check detects a wrongly placed small control even when its
pixel area is below the whole-screen snapshot tolerance.


## Composer background material

Use the same regular interactive UIGlassEffect as Messages’ entryViewStatic,
applied to the background UIView through UIKitCorePrivate. Preserve the 41 pt
capsule, 44 pt control height and bottom gap. Let the material adapt to appearance;
do not substitute a blur or draw an extra separator rim.

Run `python3 tests/ui_snapshots.py --device "$SIM_USE_DEVICE" --only ComposerMaterialUITests`
in portrait/landscape and light/dark. The Debug-only fixture hosts the production
composer over white strokes and blue. Compare its interior and top/bottom rim
against the native ChatKit references at the existing 0.99 / 0.98 precision.
The neutral half must remain within 10 of Messages’ light 253 / dark 31 samples.
The test then enters and sends a draft in the normal app.

Native reference generation and runtime checks live in
[the separate experiment](../../../../tests/experiments/message-entry-glass/README.md).
Do not regenerate these references from the candidate composer. Review actual
conversation underlap screenshots in both appearances with the same display
placement, scale and bubble position before claiming a visual match.


## Inner portrait contact inspector

Run `PortraitContactInspectorUITests` in portrait, light and dark. The contact Close
button must be in the trailing half and above 80 pt, with the conversation composer
to its left. Open/close twice, using Close and the title capsule: the latest-message
gap must remain within 1 pt and the full composer width must return. Native Back
must return to the conversation list and restore tabs. Review both intentional
portrait contact snapshot references; the cover display must still use a sheet.

When sim-use's AX outline is empty on iOS 27.3, use the calibrated rendered check:

```sh
python3 tests/verify_portrait_contact_coordinates.py --device "$SIM_USE_DEVICE" --output /tmp/portrait-contact
python3 tests/verify_contact_rotation.py --device "$SIM_USE_DEVICE" --coordinates --output /tmp/portrait-contact-rotation
```

Use Light, default Dynamic Type, inner portrait (669 × 951 pt), normal speed.
The first script captures both title/Close round trips and a four-second native
back swipe. It requires a visible contact avatar when open, none when closed,
Chat tab tint absent midway through the swipe and restored after completion.
For both openings it checks at least three intermediate contact avatar positions
spanning 40 pt and checks that the title capsule clears Back throughout both round
trips. The bottom of “See you at two!” must stay within 1 pt of its initial
height on every frame, including when the inspector settles. Keep
`contact-motion.json` and the recording. Repeat after relaunching
with the contact left open. The conversation must initially fill the screen.

For Slow Animations, start with Alex's conversation open at full width. Record
at 60 fps with `sim-use record-video`. Tap (334,48), (394,48), (334,48), (175,48)
six seconds apart. Wait six seconds, then tap (334,48), (195,48), (255,48)
with 1.1 s and 1.2 s between taps. Wait six seconds before stopping. Run
`PYTHONPATH=tests python3 -c 'from verify_portrait_contact_coordinates import verify_contact_motion; print(verify_contact_motion("/tmp/slow.mp4", check_reversal=True))'`
on the recording. Review the first two slides and the interrupted third opening.
Back must stay fixed, the title must follow the conversation width without
overlapping Back, and the contact must reverse smoothly and finish open.
Check that the newest bubble stays above the composer during the reversal.
At normal speed, close the contact, swipe from (150,350) to (150,550) over
one second, then repeat the first open and close. Capture the message above
the composer before and after the round trip. The same message must return
to its original position without scrolling to the latest message.

The rotation script rotates an already open contact through both landscapes and portrait;
the original all-frame avatar classifier must find no missing interval. Review
the recordings themselves, including consecutive frames around opening/closing
and rotation, not only the settled screenshots.

Also open Alex's contact on inner portrait, fold closed, open, and closed again
with `sim-use ios fold`, capturing each settled state. Pass: cover uses a sheet,
inner portrait uses a trailing inspector, the same contact stays open, and Close
restores the conversation. Keep the screenshots and recording with the results.

Keep the native portrait split alive while its contact remains open through inner
rotations; restore the ordinary navigation placement after closing it. Do not
replace it with another split and present a second inspector during the rotation.
The avatar-only continuity check can flag a rotating avatar clipped by the fixed
recording viewport: retain its raw failure, inspect those original frames, and
distinguish a clipped picture from a missing contact pane. Never lower its 180-pixel
criterion or report that check as passing when it fails.

## Reversing an oldest-message resize

Use the inner display in landscape-left (951 × 669 pt), default text size and
light appearance. Run `expand-restore-at-oldest` to leave Alex Morgan at its
oldest message in split view. Record with `sim-use record-video --device
"$SIM_USE_DEVICE" --fps 60 --quality 100 --output oldest-reversal.mp4`. Then run:

```sh
sim-use ios batch --device "$SIM_USE_DEVICE" \
  --step 'tap --point 903,148' --step 'sleep 0.12' \
  --step 'tap --point 903,148' --step 'sleep 3'
```

Stop the recording with Control-C. Repeat with verified Slow Animations enabled,
using a 1.2 s delay between taps and 8 s after the second tap, then restore the
previous Slow setting. Keep both videos, consecutive frames around the reversal
and the settled `sim-use describe-ui` outlines. Pass if the first bubble remains
39.7 ± 1 pt below the title, visible rows resize continuously without a vertical
step, the direction reverses before expansion settles, and the split layout and
oldest message return intact. Use the unchanged automated oldest-message checks
for the complete expansion and restoration before reviewing the reversal.
