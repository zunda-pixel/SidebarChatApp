#!/usr/bin/env python3
"""Check native headers during a landscape iPhone Duo expand-and-restore recording."""
import argparse
import subprocess

WIDTH = 475
HEIGHT = 105
FPS = 60
ROW_Y = 101  # Sample the highlight on the third conversation, below its text.


def frames(path):
    command = [
        "ffmpeg", "-v", "error", "-noautorotate", "-i", path, "-vf",
        f"transpose=clock,scale={WIDTH}:334,fps={FPS},crop={WIDTH}:{HEIGHT}:0:0",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1",
    ]
    frame_size = WIDTH * HEIGHT * 3
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        while frame := process.stdout.read(frame_size):
            if len(frame) != frame_size:
                raise ValueError("Incomplete recording frame")
            yield frame
        if process.wait():
            raise ValueError("Could not decode the recording")


def list_edge(frame):
    return 1 + max((x for x in range(240)
                    if frame[(ROW_Y * WIDTH + x) * 3 + 2] - frame[(ROW_Y * WIDTH + x) * 3] > 18),
                   default=-1)


def title_row(frame):
    return [int.from_bytes(bytes(frame[(y * WIDTH + x) * 3] < 150 for x in range(WIDTH)), "little")
            for y in range(13, 30)]


def crop(rows, left, top, width):
    mask = int.from_bytes(bytes([1]) * width, "little")
    return [(row >> (left * 8)) & mask for row in rows[top:top + 11]]


def matches(rows, template, left, width, tolerance):
    ink = sum(row.bit_count() for row in template)
    return any(
        sum((actual ^ expected).bit_count() for actual, expected in zip(crop(rows, x, y, width), template))
        <= ink * tolerance
        for x in range(max(0, left - 4), left + 5) for y in range(3, 7)
    )


def verify(path):
    recording = frames(path)
    first = next(recording, None)
    if first is None or not 180 <= (original_edge := list_edge(first)) <= 210:
        raise ValueError("Start with both panes open and sample chat 3 selected")
    button_left = 12
    header = title_row(first)
    elements = [
        ("Sidebar button", button_left, 14, 0.45),
        ("List title", 39, 34, 0.55),
        ("Detail title", original_edge + 8, 72, 0.75),
    ]
    templates = [crop(header, x, 5, width) for _, x, width, _ in elements]
    if any(sum(row.bit_count() for row in template) < 25 for template in templates):
        raise ValueError("Start with both navigation titles and the sidebar button visible")

    edges = [original_edge]
    failures = []
    for index, frame in enumerate(recording, start=1):
        edge = list_edge(frame)
        edges.append(edge)
        rows = title_row(frame)
        offset = edge - original_edge
        for (name, position, width, tolerance), template in zip(elements, templates):
            leading = position + offset
            if leading >= 4 and not matches(rows, template, leading, width, tolerance):
                failures.append(f"{index / FPS:.2f}s: {name} is obscured or out of position")
        if offset < -32 and matches(rows, templates[0], button_left, 14, 0.40):
            failures.append(f"{index / FPS:.2f}s: A sidebar button remains at the original position")

    if failures:
        raise ValueError(f"{failures[0]} ({len(failures)} failed checks)")
    if min(edges) != 0 or abs(edges[-1] - original_edge) > 2:
        raise ValueError("Record both full expansion and restoration")
    print(f"Title and sidebar placement checked across {len(edges)} frames.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    try:
        verify(parser.parse_args().recording)
    except ValueError as error:
        parser.exit(1, f"{error}\n")
