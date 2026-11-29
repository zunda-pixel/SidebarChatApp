# Conversation list and sidebar

## Sub-features

Select, deselect, scroll and toggle the sidebar in light and dark appearances.

## How to get to it (user POV)

Open Chat. Tap the first row, tap it again, then select it with the sidebar open. Also open the sidebar directly while a conversation is selected.

## Driving it with sim-use

Run the scripted journey. Use `sim-use describe-ui` for the current aliases and `sim-use swipe` within the list to scroll down to row 20 and back. Capture with `sim-use screenshot` or record both directions with `sim-use record-video`.

Check that only the selected row has a tint, that tint does not transfer to recycled rows, and rows never show arrows. Check that the bottom row is reachable and that text stays below the header with regular spacing. The scrollbar belongs to the right of the vertical toolbar when no detail is shown, with the sidebar both open and closed.

To verify that a scrolled list stays put, start the app at the top of the unselected list and run:

```sh
python3 tests/verify.py --device "$SIM_USE_DEVICE" --rows-only --settle 5 --record
```

The test scrolls to the lower rows, selects chat 14 and clears it. It compares the same rows' heights and vertical positions before and after both transitions. Review the recording for transient overlaps or gaps while the panes move.

### Soft top scroll edge

On the iPhone Duo inner display in landscape-left, use light appearance and default text size. Start at the top with the sidebar closed, select chat 1, and let the selection animation finish.

```sh
sim-use swipe 180,310 180,247 --duration 1
sim-use screenshot --output /tmp/sidebar-soft-edge.png
python3 tests/verify.py --soft-edge-screenshot /tmp/sidebar-soft-edge.png
```

The screenshot check requires FFmpeg. The row highlight and blurred row text should be visible behind the navigation title. The test checks for the final digit of chat 1 next to the title at that height. The title and sidebar button should stay readable, and the effect should stop at the divider. Inspect the same state in dark appearance. At the initial scroll position, the first row should sit below the title.

## Gotchas

Inspect both screenshots and moving frames. Run in both appearances. In dark mode compare unselected rows, the header and the detail pane with the original detail background.
