#!/usr/bin/env python3
"""Measure outward drags and releases on the unfolded, landscape Duo."""
import argparse
from statistics import median

from verify import require
from verify_selection_video import CONTENT_RIGHT, HEIGHT, WIDTH, frames

FPS = 60


def divider_width(frame):
    rows = range(60, HEIGHT - 60, 19)
    center = HEIGHT // 2 * WIDTH * 3
    candidates = []
    for column in range(100, 520):
        index = center + column * 3
        if abs(frame[index] - frame[index - 24]) < 20 or abs(frame[index] - frame[index + 24]) < 20:
            continue
        contrasts = []
        for row in rows:
            index = (row * WIDTH + column) * 3
            left = frame[index] - frame[index - 18]
            right = frame[index] - frame[index + 18]
            if left * right > 0 and min(abs(left), abs(right)) >= 6:
                contrasts.append(min(abs(left), abs(right)))
        if contrasts:
            candidates.append((len(contrasts), median(contrasts), column))
    score, _, column = max(candidates, default=(0, 0, 0))
    require(score >= len(rows) * 0.3, "Cannot locate the divider and grip together")
    line = [(position, contrast) for coverage, contrast, position in candidates
            if abs(position - column) <= 1 and coverage >= len(rows) * 0.3]
    center_column = sum(position * weight for position, weight in line) / sum(weight for _, weight in line)
    return (center_column + 0.5) * 951 / WIDTH + 0.5


def tiled_width(frame, index):
    trailing = CONTENT_RIGHT - 28
    bubble = [(row * WIDTH + trailing) * 3 for row in range(395, 475)]
    require(any(frame[pixel] < 80 and frame[pixel + 2] >= 200 for pixel in bubble),
            f"Detail dimmed behind the list at frame {index}")
    width = divider_width(frame)
    edge = round(width * WIDTH / 951)
    avatar = []
    for column in range(edge, min(edge + 100, CONTENT_RIGHT)):
        matches = 0
        for row in range(35, 42):
            pixel = (row * WIDTH + column) * 3
            red, green, blue = frame[pixel:pixel + 3]
            if red < 110 and green - red > 20 and blue - red > 25 and abs(blue - green) < 45:
                matches += 1
        if matches >= 4:
            avatar.append(column)
    require(len(avatar) >= 10, f"Missing conversation title beside the list at frame {index}")
    inset = avatar[0] * 951 / WIDTH - width
    require(abs(inset - 26) <= 2,
            f"Avatar is {inset:.1f} pt from divider at frame {index}, expected 26 pt")
    return width


def check_return(widths, limit, direction, scale):
    offsets = [(width - limit) * direction for width in widths]
    peak = next((index for index, offset in enumerate(offsets) if offset > 50), None)
    require(peak is not None, f"Expected a drag beyond {limit} pt")
    end = next((index for index in range(peak, len(offsets)) if offsets[index] <= 1), None)
    require(end is not None, f"Did not return to {limit} pt")
    distance = max(offsets[peak:end])
    start = max(index for index in range(peak, end) if offsets[index] >= distance - 1.5)
    require(distance < 145, f"Expected resistance beyond {limit} pt, got {distance:.1f} pt")
    returning = offsets[start:end + 1]
    require(all(-1.5 <= previous - current < distance * 0.5 for previous, current in zip(returning, returning[1:])),
            f"Jump or reversal returning to {limit} pt")
    duration = (end - start) / FPS
    require(0.10 * scale <= duration <= 0.35 * scale, f"Unexpected return time: {duration:.2f} s")
    require(returning[len(returning) // 2] < distance * 0.4, f"No ease-out returning to {limit} pt")
    require(len(set(returning)) >= 5, f"Too few intermediate positions returning to {limit} pt")
    settled = offsets[end:end + 10]
    require(len(settled) == 10 and max(map(abs, settled)) <= 1, f"Did not settle at {limit} pt")
    print(f"{limit} pt: {distance:.1f} pt beyond the limit, settled in {duration:.2f} s without overshoot")
    return widths[end + 10:]


def check_regrab(widths):
    require(widths and max(widths) > 550, "Expected a drag past the upper limit")
    returning = widths[widths.index(max(widths)):]
    require(all(-1.5 <= previous - current <= 25 for previous, current in zip(returning, returning[1:])),
            "Divider jumped or reversed after re-grabbing")
    settled = returning[-FPS // 2:]
    require(len(settled) == FPS // 2 and max(settled) - min(settled) <= 1 and 325 <= settled[-1] <= 365,
            "Divider did not stay at the new width after release")
    print(f"Re-grab settled at {settled[-1]:.1f} pt")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video")
    parser.add_argument("--repeat", action="store_true", help="Check the split through right, left, left, right drags")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--slow", action="store_true")
    mode.add_argument("--regrab", action="store_true")
    args = parser.parse_args()
    if args.repeat and args.regrab:
        parser.error("--repeat and --regrab use different recordings")
    track = [tiled_width(frame, index) if args.repeat or args.regrab else divider_width(frame)
             for index, frame in enumerate(frames(args.video, fps=FPS))]
    if args.regrab:
        check_regrab(track)
    else:
        scale = 10 if args.slow else 1
        remaining = check_return(track, 475.5, 1, scale)
        remaining = check_return(remaining, 280, -1, scale)
        if args.repeat:
            remaining = check_return(remaining, 280, -1, scale)
            check_return(remaining, 475.5, 1, scale)
