#!/usr/bin/env python3
"""Check that message text stays visible while expanding and restoring chat 5."""
import argparse

from verify_selection_video import CONTENT_RIGHT, FPS, WIDTH, frames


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


def verify(path):
    edges = []
    counts = []
    for frame in frames(path):
        edge = list_edge(frame)
        edges.append(edge)
        counts.append(message_ink(frame, edge))
    if not edges or not 300 <= edges[0] <= 330 or min(edges) != 0 or abs(edges[-1] - edges[0]) > 3:
        raise ValueError("Record both full expansion and restoration with sample chat 5 selected")
    baseline = counts[0]
    if baseline < 4000:
        raise ValueError("Start with all six messages visible in light appearance")
    for index, count in enumerate(counts):
        if count < baseline * 0.92:
            raise ValueError(f"{index / FPS:.2f}s: message text is clipped ({count / baseline:.0%} of the starting ink)")
    print(f"Message text stayed visible across {len(counts)} frames.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    try:
        verify(parser.parse_args().recording)
    except ValueError as error:
        parser.exit(1, f"{error}\n")
