#!/usr/bin/env python3
"""Verify that upper bubbles enter horizontally when reopening a sample chat.

Record the unfolded Duo in landscape-left, light appearance, default text size,
blue tint and Slow Animations. Close Alex Morgan, then open Jamie Chen and wait
until settled. All sample chats must still have their original message history.
"""
import argparse
import statistics
import subprocess

WIDTH, HEIGHT, FPS = 950, 668, 30


def pane_edge(frame):
    def contrast(x):
        total = 0
        for y in range(5, 24):
            index = (y * WIDTH + x) * 3
            color = frame[index:index + 3]
            if min(color) > 150 and max(color) - min(color) < 8:
                total += max(0, min(frame[index - 9], frame[index + 9]) - color[0])
        return total
    strength, x = max((contrast(x), x) for x in range(350, 867))
    return x if strength >= 57 else None


def upper_bubble(frame, edge):
    rows = []
    for y in range(90, 220):
        count = 0
        for x in range(min(866, edge + 110), 867):
            index = (y * WIDTH + x) * 3
            red, green, blue = frame[index:index + 3]
            count += blue - red > 75 and blue - green > 30
        if count >= 5:
            rows.append(y)
    groups = []
    for y in rows:
        if not groups or y != groups[-1][-1] + 1:
            groups.append([y])
        else:
            groups[-1].append(y)
    groups = [group for group in groups if len(group) >= 20]
    return (groups[-1][0], groups[-1][-1]) if groups else None


def verify(path):
    command = [
        "ffmpeg", "-v", "error", "-i", path, "-vf",
        f"transpose=clock:passthrough=landscape,scale={WIDTH}:{HEIGHT},fps={FPS},format=rgb24",
        "-f", "rawvideo", "pipe:1",
    ]
    measurements = []
    frame_size = WIDTH * HEIGHT * 3
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        number = 0
        while frame := process.stdout.read(frame_size):
            if len(frame) != frame_size:
                raise RuntimeError("Incomplete video frame")
            edge = pane_edge(frame)
            if edge is not None and edge <= 650:
                measurements.append((number / FPS, edge, upper_bubble(frame, edge)))
            number += 1
        if process.wait():
            raise RuntimeError("Could not decode the recording")
    settled = [bubble for _, edge, bubble in measurements[-10:] if edge < 410 and bubble]
    moving = [sample for sample in measurements if 425 <= sample[1] <= 650]
    if len(settled) < 5 or len(moving) < 5:
        raise RuntimeError("Record the full selection with Slow Animations, ending in settled split view")
    expected = tuple(statistics.median(bubble[index] for bubble in settled) for index in (0, 1))
    for time, _, bubble in moving:
        if bubble is None or any(abs(actual - target) > 2 for actual, target in zip(bubble, expected)):
            raise RuntimeError(f"Upper bubble descends or is missing at {time:.3f}s: {bubble}, expected {expected}")
    print(f"Upper bubble stays at its settled height through {len(moving)} moving frames.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video")
    verify(parser.parse_args().video)
