#!/usr/bin/env python3
"""Check that message text stays visible and reflows while expanding and restoring chat 5.

Record Avery Brooks scrolled to its oldest messages, so the long third message
("I'm free on Saturday. …") is visible. See the detail feature procedure.
"""
import argparse

from verify_selection_video import CONTENT_RIGHT, WIDTH, frames, ink_bounds

FPS = 60
# The fifth row's selection background starts 20 pt inside the list. These lines cross it
# 3 to 6 pt below its top, above the avatar and the name, where its 26 pt corners take 12 pt.
HIGHLIGHT_LINES = range(347, 351)
HIGHLIGHT_MARGIN = round((20 + 12) * WIDTH / 951)
# Between the detail title and the composer.
MESSAGE_LINES = range(75, 470, 2)


def tinted(frame, x, y):
    red, green, blue = frame[(y * WIDTH + x) * 3:(y * WIDTH + x) * 3 + 3]
    return blue - red > 75 and blue - green > 30


def list_edge(frame):
    """The list's trailing edge, or 0 once the selected row has left the screen."""
    edge = 0
    for y in HIGHLIGHT_LINES:
        start = next((x for x in range(31) if tinted(frame, x, y)), None)
        if start is None:
            continue
        end = start
        while end + 1 < WIDTH and tinted(frame, end + 1, y):
            end += 1
        # Blue text and outgoing bubbles in the expanded detail are shorter or start further right.
        if end - start >= 40 or start == 0:
            edge = max(edge, end + HIGHLIGHT_MARGIN)
    return edge


def line(frame, y, left, right, channel):
    return frame[(y * WIDTH + left) * 3 + channel:(y * WIDTH + right) * 3:3]


def message_ink(frame, edge):
    return sum(
        sum(value < 150 for value in line(frame, y, edge + 8, CONTENT_RIGHT - 8, 0))
        for y in MESSAGE_LINES
    )


def long_bubble(frame, edge):
    """The width of the widest incoming bubble and the lines it covers."""
    fills = {}
    for y in MESSAGE_LINES:
        reds = line(frame, y, edge + 8, CONTENT_RIGHT - 8, 0)
        blues = line(frame, y, edge + 8, CONTENT_RIGHT - 8, 2)
        fills[y] = sum(215 <= red <= 238 and abs(red - blue) <= 7 for red, blue in zip(reds, blues))
    width = max(fills.values())
    if width == 0:
        return 0, None
    # Lines through the text keep at least a quarter of the fill. Other bubbles are separated by unfilled lines.
    lines = list(fills)
    top = bottom = max(range(len(lines)), key=lambda index: fills[lines[index]])
    while top > 0 and fills[lines[top - 1]] >= width * 0.25:
        top -= 1
    while bottom + 1 < len(lines) and fills[lines[bottom + 1]] >= width * 0.25:
        bottom += 1
    top, bottom = lines[top], lines[bottom]
    return width, (top, bottom)


def verify(path):
    edges = []
    counts = []
    widths = []
    text_widths = []
    for frame in frames(path, fps=FPS):
        edge = list_edge(frame)
        edges.append(edge)
        counts.append(message_ink(frame, edge))
        width, lines = long_bubble(frame, edge)
        widths.append(width)
        text = lines and ink_bounds(frame, edge + 8, CONTENT_RIGHT - 8, lines[0], lines[1] + 1, 140)
        text_widths.append(text[1] - text[0] if text else 0)
    if not edges or not 300 <= edges[0] <= 330 or min(edges) != 0 or abs(edges[-1] - edges[0]) > 3:
        raise ValueError("Record both full expansion and restoration with sample chat 5 selected")
    baseline = counts[0]
    if baseline < 2000 or widths[0] < 250:
        raise ValueError("Start at the oldest messages in light appearance, with the long third message visible")
    for index, count in enumerate(counts):
        if count < baseline * 0.92:
            raise ValueError(f"{index / FPS:.2f}s: message text is clipped ({count / baseline:.0%} of the starting ink)")
    if max(width for edge, width in zip(edges, widths) if edge == 0) < widths[0] + 60:
        raise ValueError("The long bubble should widen after expansion")
    if abs(widths[-1] - widths[0]) > 5:
        raise ValueError("Restoration must return the long bubble to its starting width")
    expanded_index = edges.index(0)
    moving_widths = [
        width for edge, width in zip(edges[:expanded_index], widths[:expanded_index])
        if 5 < edge < edges[0] - 15
    ]
    intermediate_widths = {
        width for width in moving_widths if widths[0] + 15 < width < max(widths) - 15
    }
    if len(intermediate_widths) < 3 or moving_widths[-1] - moving_widths[0] < 60:
        raise ValueError("The long bubble must widen progressively as the pane expands")
    if not any(
        width > text_widths[0] + 30 and edge > 5
        for edge, width in zip(edges[:expanded_index], text_widths[:expanded_index])
    ):
        raise ValueError("The long message must reflow before pane expansion finishes")
    restore_index = max(index for index, edge in enumerate(edges) if edge == 0)
    restoring_text_widths = [
        width for edge, width in zip(edges[restore_index + 1:], text_widths[restore_index + 1:])
        if 5 < edge < edges[-1] - 15
    ]
    if not restoring_text_widths or max(restoring_text_widths) < text_widths[-1] + 30:
        raise ValueError("The long message must still use wider wrapping after narrowing begins")
    if restoring_text_widths[0] < restoring_text_widths[-1] + 30:
        raise ValueError("The long message must reflow progressively while narrowing")
    print(f"Message text stayed visible across {len(counts)} frames.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    try:
        verify(parser.parse_args().recording)
    except ValueError as error:
        parser.exit(1, f"{error}\n")
