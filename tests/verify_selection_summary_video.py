#!/usr/bin/env python3
"""Verify the no-conversation Select and Done transitions in a landscape Duo recording."""
import argparse
from collections import Counter
from statistics import median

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


def divider_x(frame):
    # Sample down the full-height line, outside the top and bottom controls.
    rows = range(108, 440, 19)
    for x in range(WIDTH - 3, WIDTH // 3, -1):
        hits = 0
        for y in rows:
            pixel = (y * WIDTH + x) * 3
            value = frame[pixel]
            hits += frame[pixel - 6] - value >= 5 and frame[pixel + 6] - value >= 5
        if hits >= len(rows) * 0.75:
            return x
    return None


def done_x(frame):
    y = round(48 * HEIGHT / 669)
    blue = [x for x in range(150, WIDTH - 60)
            if frame[(y * WIDTH + x) * 3 + 2] - frame[(y * WIDTH + x) * 3] >= 20]
    return (blue[0] + blue[-1]) / 2 if len(blue) > 12 else None


def verify_controls(controls, first_settled, last_settled):
    entering = controls[:first_settled]
    leaving = controls[last_settled:]
    for phase, samples in (("Select", entering), ("Done", leaving)):
        require(any(edge is not None and edge >= WIDTH - 12 for edge, _ in samples),
                f"The divider must travel all the way to the window edge during {phase}")
    done_positions = {x for edge, x in entering if x is not None and edge is not None}
    require(len(done_positions) >= 4 and max(done_positions) - min(done_positions) >= 200,
            "Done must move with the list as it enters selection mode")
    for index, (edge, button) in enumerate(leaving, last_settled):
        require(edge is None or button is None or edge - button <= 100,
                f"A detached Done capsule remains at {index / 60:.2f} s (x={button}, divider x={edge})")


def require_slide(positions, settled_x, action):
    offsets = {x - settled_x for x in positions if x is not None and x > settled_x + 8}
    require(len(offsets) >= 4 and max(offsets) >= 70,
            f"The selection summary must travel horizontally during {action}: observed offsets {sorted(offsets)}")


def verify_divider_exit(video):
    # Median brightness down the last column isolates the vertical line from row separators.
    edge = [median(frame[(y * WIDTH + WIDTH - 1) * 3] for y in range(103, HEIGHT - 90, 17))
            for frame in frames(video, fps=60)]
    require(len(edge) >= 30 and max(edge[:6] + edge[-6:]) < 6,
            "Record the dark selection screen through the settled list")
    peak = max(edge)
    require(peak >= 20, "The divider must reach the rightmost pixel")
    visible = [i for i, value in enumerate(edge) if value >= peak * 0.75]
    require(visible[-1] - visible[0] <= 2,
            f"Divider lingered at the right edge from frame {visible[0]} to {visible[-1]}")
    print(f"Divider exited at the right edge without lingering ({len(visible)} full-contrast frames).")


def verify_sidebar_entry(video):
    # The blue Done capsule follows the trailing edge of the resizing list.
    positions = [done_x(frame) for frame in frames(video, fps=60)]
    require(len(positions) >= 30 and positions[-1] is not None, "Record until Done settles")
    end = positions[-1]
    scale = 951 / WIDTH
    require(any(x is not None and (x - end) * scale > 300 for x in positions),
            "Start with the tiled sidebar open and capture the full slide")
    start = next(i for i, x in enumerate(positions) if x is not None and abs(x - end) * scale <= 16)
    tail = positions[start:]
    require(None not in tail and len(tail) >= 6, "Keep Done visible through the end of selection")
    steps = [abs(b - a) * scale for a, b in zip(tail, tail[1:])]
    require(max(steps) <= 6, f"Done jumped {max(steps):.1f} pt at frame {start + steps.index(max(steps)) + 1}")
    require(len(set(tail)) >= 4, "Capture intermediate positions in the last 16 pt")
    print(f"Maximum step in the last 16 pt of sidebar entry: {max(steps):.1f} pt")


def verify(video, opening, closing, controls):
    observations = []
    control_positions = []
    for frame in frames(video, fps=60):
        observations.append((summary_x(frame), first_avatar_x(frame)))
        if controls:
            control_positions.append((divider_x(frame), done_x(frame)))
    counts = Counter(x for x, _ in observations if x is not None)
    require(counts, "Record the settled selection summary")
    settled_x, _ = counts.most_common(1)[0]
    settled = [i for i, (x, _) in enumerate(observations) if x is not None and abs(x - settled_x) <= 3]
    require(len(settled) >= 8, "Keep the settled summary on screen between taps")

    if controls:
        verify_controls(control_positions, settled[0], settled[-1])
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
    phase.add_argument("--divider-exit", action="store_true",
                       help="Check Done from the list without an open conversation in dark Slow Animations")
    phase.add_argument("--from-sidebar", action="store_true",
                       help="Check the end of Select from the open tiled sidebar on a dark Duo")
    parser.add_argument("--controls", action="store_true",
                        help="Also verify the divider and Done in a light Slow Animations recording with the sidebar closed")
    args = parser.parse_args()
    if args.divider_exit:
        verify_divider_exit(args.video)
    elif args.from_sidebar:
        verify_sidebar_entry(args.video)
    else:
        verify(args.video, not args.closing_only, not args.opening_only, args.controls)
