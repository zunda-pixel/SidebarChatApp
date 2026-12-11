#!/usr/bin/env python3
"""Verify the no-conversation Select and Done transitions in a landscape Duo recording."""
import argparse
from collections import Counter

from verify import require
from verify_selection_video import HEIGHT, WIDTH, frames


def summary_x(frame):
    center = HEIGHT // 2
    background = frame[((center - 24) * WIDTH + WIDTH - 8) * 3]
    columns = [x for x in range(WIDTH // 2, WIDTH - 1)
               if sum(abs(frame[(y * WIDTH + x) * 3] - background) >= 42
                      for y in range(center - 11, center + 12)) >= 2]
    # This band crosses the centered text, away from titles and toolbars.
    return columns[0] if len(columns) > 12 else None


def first_avatar_x(frame):
    y = round(116 * HEIGHT / 669)
    columns = []
    for x in range(WIDTH):
        offset = (y * WIDTH + x) * 3
        red, green, blue = frame[offset:offset + 3]
        if 20 < red < 110 and green - red > 28 and blue - red > 28 and abs(green - blue) < 35:
            columns.append(x)
    return columns[0] if len(columns) > 8 else None


def require_slide(positions, settled_x, action):
    offsets = {x - settled_x for x in positions if x is not None and x > settled_x + 8}
    require(len(offsets) >= 4 and max(offsets) >= 70,
            f"The selection summary must travel horizontally during {action}: observed offsets {sorted(offsets)}")


def verify(video, opening, closing):
    observations = [(summary_x(frame), first_avatar_x(frame)) for frame in frames(video, fps=60)]
    counts = Counter(x for x, _ in observations if x is not None)
    require(counts, "Record the settled selection summary")
    settled_x, _ = counts.most_common(1)[0]
    settled = [i for i, (x, _) in enumerate(observations) if x is not None and abs(x - settled_x) <= 3]
    require(len(settled) >= 8, "Keep the settled summary on screen between taps")

    if opening:
        require_slide([x for x, _ in observations[:settled[0]]], settled_x, "Select")
    if closing:
        leaving = observations[settled[-1]:]
        require(len(leaving) >= 12 and all(x is None for x, _ in leaving[-12:]),
                "Record until Done has restored the full-width list")
        for i, (_, avatar) in enumerate(leaving, settled[-1]):
            require(avatar is not None and 25 <= avatar <= 90,
                    f"The first conversation left the leading side at {i / 60:.2f} s (avatar x: {avatar})")
        require_slide([x for x, _ in leaving], settled_x, "Done")
    print(f"Selection summary motion verified across {len(observations)} frames.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video")
    phase = parser.add_mutually_exclusive_group()
    phase.add_argument("--opening-only", action="store_true")
    phase.add_argument("--closing-only", action="store_true")
    args = parser.parse_args()
    verify(args.video, not args.closing_only, not args.opening_only)
