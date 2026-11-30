# Detail pane and transitions

## Sub-features

Slide the panes on selection and deselection. Expand and restore the detail using the right toolbar.

## How to get to it (user POV)

Select a sample conversation with the sidebar open, then tap the same row to clear it. Select it again and use the right-side expansion button.

## Driving it with sim-use

Run the scripted journey with recording. For timing checks, enable Simulator Slow Animations and record while using `sim-use ios batch` to send a second tap before the first transition settles. Use the current outline or recording to locate the visible row as it moves. Reverse selection in both directions and press the right toolbar button twice while its animation is in flight.

Inspect intermediate frames. The three panes should slide together without a vertical jump, overlap, or temporary squeeze. Compare successive frames for apparent detail enlargement and premature title disappearance. The title and content should travel with the detail pane. The divider follows the list edge to the top and disappears when the detail closes. During expansion the list title and sidebar button travel with the list, and the right toolbar button remains available.

### Sidebar and title during expansion

On the open iPhone Duo in landscape-left, close the sidebar, select the first conversation, and wait for both titles. Record at 60 fps with `sim-use record-video`, tap the right toolbar's expand button, wait until settled, then tap restore and stop the recording after both titles return. Check the frames in both directions. The detail title should move horizontally with the preview, and the list title should leave and enter with the list rows. The preview should slide horizontally at a constant height and return to its starting position. Run the `--chat-sidebar-titles` assertions to check the settled preview frames. Capture the recording and the first timestamp of any title jump, disappearance, or mismatch.

### Selection slide regression

Use a light-mode iPhone Duo simulator with the inner display open in landscape-left, default text size and Slow Animations enabled. Scroll to the top and open the sidebar with no conversation selected. The fifth row must be visible. Record this single selection and keep the settled result at the end.

```sh
output="$(mktemp -d /tmp/sidebar-selection.XXXXXX)"
sim-use record-video --fps 60 --scale 0.5 --output "$output/selection.mp4" &
recording=$!
sleep 1
sim-use tap --label 'サンプルチャット 5'
sleep 5
kill -INT "$recording"
wait "$recording"
python3 tests/verify_selection_video.py "$output/selection.mp4"
```

The check requires FFmpeg. It compares visible intermediate frames with the settled frame, using the selected row edge as the divider reference. It checks title width and leftward motion once the title fits onscreen, and compares the preview's vertical position and horizontal offset from the divider. Review how the right edge enters the viewport and confirm that the pane reveals at its settled width. Keep the recording and the timestamps from the test output.

## Gotchas

Verify in the recording that the preview is visibly inside the right pane. If the detail appears to enlarge during selection or the title disappears early during deselection, record the failing frame and its timestamp.
