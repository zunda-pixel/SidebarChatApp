#!/usr/bin/env python3
"""Require the contact inspector and live landscape list to move concurrently.

Record Jamie Chen (row 2) opening and closing its contact from split detail,
starting and ending with the list visible, in landscape-left and light appearance.
"""
import argparse
from verify_contact_video import frames, pixel


def geometry(frame):
    edge = max((x for x in range(400)
                if (lambda c: c[2] > 180 and c[0] < 70)(pixel(frame, x, 240))), default=-1) + 1
    avatar = [x for x in range(550, 951)
              if (lambda c: c[0] < 65 and 75 < c[1] < 135 and 80 < c[2] < 150)(pixel(frame, x, 130))]
    return edge, (avatar[0] + avatar[-1]) / 2 if avatar else 951


def verify(path):
    measured = [geometry(frame) for frame in frames(path)]
    if not measured or not 350 < measured[0][0] < 400:
        raise ValueError("Start with Jamie Chen selected in split detail")
    if abs(measured[-1][0] - measured[0][0]) > 2:
        raise ValueError("End after closing the contact and restoring the list")
    moving = {"opening": [], "closing": []}
    overlap = {"opening": [], "closing": []}
    for index, (before, after) in enumerate(zip(measured, measured[1:]), 1):
        delta = after[0] - before[0]
        if abs(delta) <= 1:
            continue
        direction = "opening" if delta < 0 else "closing"
        moving[direction].append(index)
        contact_delta = after[1] - before[1]
        if (delta < 0 and contact_delta < -0.5) or (delta > 0 and contact_delta > 0.5):
            overlap[direction].append(index)
    for direction in moving:
        if len(moving[direction]) < 4:
            raise ValueError(f"The list snaps while {direction}: {len(moving[direction])} moving frames")
        if len(overlap[direction]) < 2:
            raise ValueError(f"The contact and list move in separate stages while {direction}")
        print(f"{direction}: {len(moving[direction])} list-motion frames, "
              f"{len(overlap[direction])} concurrent contact-motion frames")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    try:
        verify(parser.parse_args().recording)
    except ValueError as error:
        parser.exit(1, f"{error}\n")
