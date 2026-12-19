#!/usr/bin/env python3
"""Require the split list's search field to stay drawn while the tiled sidebar reverses.

Record the landscape iPhone Duo inner display in light appearance with the Chat list visible and
search empty, while Alex Morgan is selected and deselected repeatedly before each transition
settles. Every frame must draw the search field's magnifier inside the list column, and the
magnifier must not jump between consecutive frames, so the field neither disappears nor leaves the
list for a frame.
"""
import argparse

from verify_contact_video import FPS, frames, pixel

BAND = range(600, 642)  # The bottom search field, above the home indicator.
COLUMNS = range(0, 700)  # Never reaches the conversation's composer at the trailing edge.
# A single frame may not leave the path between its neighbors by more than this. Fast motion and
# repeated recording frames move the field steadily, so they never form such a spike.
MAXIMUM_SPIKE = 30


def is_magnifier(color):
    return max(color) < 70


def magnifier(frame):
    """The leftmost column of the magnifier glyph, or None when no field is drawn."""
    columns = [x for x in COLUMNS if sum(is_magnifier(pixel(frame, x, y)) for y in BAND) >= 2]
    return columns[0] if columns else None


def failures(positions):
    found = []
    for index, position in enumerate(positions):
        if position is None:
            found.append(f"frame {index} ({index / FPS:.3f} s): the search field is not drawn")
        elif 0 < index < len(positions) - 1 and None not in (positions[index - 1], positions[index + 1]):
            before, after = position - positions[index - 1], position - positions[index + 1]
            if before * after > 0 and min(abs(before), abs(after)) > MAXIMUM_SPIKE:
                found.append(f"frame {index} ({index / FPS:.3f} s): the search field jumps "
                             f"{before:+d} pt for one frame")
    return found


def verify(path):
    positions = [magnifier(frame) for frame in frames(path)]
    if not positions or positions[0] is None:
        raise ValueError("Start with the Chat list and its search field visible")
    moving = sum(1 for before, after in zip(positions, positions[1:])
                 if before is not None and after is not None and abs(after - before) >= 1)
    if moving < 10:
        raise ValueError(f"The search field moved in only {moving} frames; record the sidebar reversing")
    found = failures(positions)
    if found:
        raise ValueError("\n".join(found))
    print(f"{len(positions)} frames, search field drawn in each, {moving} moving frames")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    try:
        verify(parser.parse_args().recording)
    except ValueError as error:
        parser.exit(1, f"{error}\n")
