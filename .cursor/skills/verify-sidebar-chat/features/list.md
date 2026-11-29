# Conversation list and sidebar

## Sub-features

Select, deselect, scroll and toggle the sidebar in light and dark appearances.

## How to get to it (user POV)

Open Chat. Tap the first row, tap it again, then select it with the sidebar open. Also open the sidebar directly while a conversation is selected.

## Driving it with sim-use

Run the scripted journey. Use `sim-use describe-ui` for the current aliases and `sim-use swipe` within the list to scroll down to row 20 and back. Capture with `sim-use screenshot` or record both directions with `sim-use record-video`.

Check that only the selected row has a tint, that tint does not transfer to recycled rows, and rows never show arrows. Check that the bottom row is reachable and that text stays below the header with regular spacing. The scrollbar belongs to the right of the vertical toolbar when no detail is shown, with the sidebar both open and closed.

## Gotchas

Inspect both screenshots and moving frames. Run in both appearances. In dark mode compare unselected rows, the header and the detail pane with the original detail background.
