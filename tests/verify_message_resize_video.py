#!/usr/bin/env python3
"""Check that message text stays visible while expanding and restoring chat 5."""
import argparse

from verify_selection_video import CONTENT_RIGHT, FPS, WIDTH, frames, ink_bounds


def list_edge(frame):
    # Sample the selected fifth row. The highlight starts at the display edge.
    start = 269 * WIDTH * 3
    for x in range(WIDTH // 2):
        red, green, blue = frame[start + x * 3:start + x * 3 + 3]
        if blue - red < 16 or green - red < 8:
            return x
    raise ValueError("Could not find the right edge of the selected row")


def message_ink(frame, edge):
    return sum(
        sum(pixel < 150 for pixel in frame[(y * WIDTH + edge + 8) * 3:(y * WIDTH + CONTENT_RIGHT - 8) * 3:3])
        for y in range(75, 380)
    )


def long_bubble_width(frame, edge):
    # The third message is the first long incoming bubble.
    return max(
        sum(215 <= frame[pixel] <= 238 and abs(frame[pixel] - frame[pixel + 2]) <= 7
            for pixel in range((y * WIDTH + edge + 8) * 3, (y * WIDTH + CONTENT_RIGHT - 8) * 3, 3))
        for y in range(155, 164)
    )


def verify(path):
    edges = []
    counts = []
    widths = []
    text_widths = []
    for frame in frames(path):
        edge = list_edge(frame)
        edges.append(edge)
        counts.append(message_ink(frame, edge))
        widths.append(long_bubble_width(frame, edge))
        # Isolate the third message from the neighboring outgoing bubbles.
        text = ink_bounds(frame, edge + 24, CONTENT_RIGHT - 8, 158, 193, 140)
        text_widths.append(text[1] - text[0] if text else 0)
    if not edges or not 300 <= edges[0] <= 330 or min(edges) != 0 or abs(edges[-1] - edges[0]) > 3:
        raise ValueError("Record both full expansion and restoration with sample chat 5 selected")
    baseline = counts[0]
    if baseline < 4000:
        raise ValueError("Start with all six messages visible in light appearance")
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
