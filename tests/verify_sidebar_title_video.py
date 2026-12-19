#!/usr/bin/env python3
"""Check that the Chat list title remains visible in a light iPhone Duo recording."""
import argparse
import subprocess

WIDTH = 475
HEADER_HEIGHT = 40
FPS = 60
TITLE_LEFT = 39
TITLE_WIDTH = 34
TITLE_MASK = int.from_bytes(bytes([1]) * TITLE_WIDTH, "little")
INK_THRESHOLD = 150


def header_frames(path):
    command = [
        "ffmpeg", "-v", "error", "-noautorotate", "-i", path, "-vf",
        f"transpose=clock,scale={WIDTH}:334,fps={FPS},crop={WIDTH}:{HEADER_HEIGHT}:0:0",
        "-f", "rawvideo", "-pix_fmt", "gray", "pipe:1",
    ]
    frame_size = WIDTH * HEADER_HEIGHT
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        while frame := process.stdout.read(frame_size):
            if len(frame) != frame_size:
                raise ValueError("Incomplete navigation bar frame")
            yield [
                int.from_bytes(bytes(pixel < INK_THRESHOLD for pixel in frame[y * WIDTH:(y + 1) * WIDTH]), "little")
                for y in range(15, 33)
            ]
        if process.wait():
            raise ValueError("Could not decode the recording")


def verify(path):
    frames = header_frames(path)
    first = next(frames, None)
    if first is None:
        raise ValueError("Empty recording")
    # Use the settled, closed-sidebar title in the first frame as the template.
    template = [(row >> (8 * TITLE_LEFT)) & TITLE_MASK for row in first[3:14]]
    ink = sum(row.bit_count() for row in template)
    if ink < 60:
        raise ValueError("Start with the conversation list title visible and the sidebar closed")

    positions = [TITLE_LEFT]
    misses = []
    for index, rows in enumerate(frames, start=1):
        difference, left = min(
            (sum(((row >> (8 * x) & TITLE_MASK) ^ expected).bit_count()
                 for row, expected in zip(rows[y:y + len(template)], template)), x)
            for x in range(31, 191) for y in range(2, 5)
        )
        # Allow anti-aliasing and subpixel movement in the captured text.
        if difference > ink * 0.74:
            misses.append(f"{index / FPS:.2f}s")
        positions.append(left)

    if misses:
        raise ValueError(f"List title is obscured in {len(misses)} frames, first at {misses[0]}")
    if max(positions) < 130 or abs(positions[-1] - TITLE_LEFT) > 4:
        raise ValueError("Record the sidebar opening and then fully closing")
    print(f"List title remains visible in all {len(positions)} frames.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    args = parser.parse_args()
    try:
        verify(args.recording)
    except ValueError as error:
        parser.exit(1, f"{error}\n")
