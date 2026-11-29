# Detail pane and transitions

## Sub-features

Slide the panes on selection and deselection. Expand and restore the detail using the right toolbar.

## How to get to it (user POV)

Select a sample conversation with the sidebar open, then tap the same row to clear it. Select it again and use the right-side expansion button.

## Driving it with sim-use

Run the scripted journey with recording. For timing checks, enable Simulator Slow Animations and record while using `sim-use ios batch` to send a second tap before the first transition settles. Use the current outline or recording to locate the visible row as it moves. Reverse selection in both directions and press the right toolbar button twice while its animation is in flight.

Inspect intermediate frames. The three panes should slide together without a vertical jump, overlap, or temporary squeeze. Compare successive frames for apparent detail enlargement and premature title disappearance. The title and content should travel with the detail pane. The divider follows the list edge to the top and disappears when the detail closes. During expansion the list title and sidebar button travel with the list, and the right toolbar button remains available.

## Gotchas

Verify in the recording that the preview is visibly inside the right pane. If the detail appears to enlarge during selection or the title disappears early during deselection, record the failing frame and its timestamp.
