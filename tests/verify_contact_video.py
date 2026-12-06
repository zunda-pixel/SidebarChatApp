#!/usr/bin/env python3
"""Check that opening the contact from the expanded conversation only narrows the conversation.

Record the landscape iPhone Duo inner display in light appearance from the expanded conversation
until the contact inspector has settled. The title capsule's avatar and the received bubbles'
leading edge must stay in place in every frame, and the contact picture must be visible to the
right at the end.
"""
import argparse
import subprocess

WIDTH = 951
HEIGHT = 669
FPS = 60
BAND = range(80, 540, 2)  # Below the title, above the composer.
AVATAR = (38, 99, 110)


def is_portrait(path):
    """Simulator recordings of the landscape display are stored in portrait; screen recordings are not."""
    size = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
         "-of", "csv=p=0", path], capture_output=True, text=True, check=True,
    ).stdout.split()[0].split(",")
    return int(size[0]) < int(size[1])


def frames(path):
    rotate = "transpose=clock," if is_portrait(path) else ""
    command = [
        "ffmpeg", "-v", "error", "-noautorotate", "-i", path, "-vf",
        f"{rotate}scale={WIDTH}:{HEIGHT},fps={FPS}",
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


def pixel(frame, x, y):
    offset = (y * WIDTH + x) * 3
    return frame[offset], frame[offset + 1], frame[offset + 2]


def is_received_bubble(color):
    red, green, blue = color
    return 215 <= min(color) and max(color) <= 245 and abs(red - blue) < 10 and abs(green - blue) < 10


def leading_edge(frame):
    """The leftmost received-bubble column in the message band, or None without bubbles."""
    edges = [next((x for x in range(WIDTH // 2) if is_received_bubble(pixel(frame, x, y))), None)
             for y in BAND]
    edges = [edge for edge in edges if edge is not None]
    return min(edges) if len(edges) >= 20 else None


def is_avatar(color):
    return all(abs(channel - expected) <= 14 for channel, expected in zip(color, AVATAR))


def title_avatar(frame):
    """The leftmost column of the title capsule's avatar, or None when it is off screen."""
    columns = [x for x in range(WIDTH // 3) for y in range(30, 66, 2) if is_avatar(pixel(frame, x, y))]
    return min(columns) if len(columns) >= 20 else None


def shows_contact(frame):
    return sum(
        is_avatar(pixel(frame, x, y)) for x in range(WIDTH // 2, WIDTH, 3) for y in range(80, 260, 3)
    ) >= 200


def verify(path, tolerance):
    samples = []
    first_contact = None
    last = None
    for index, frame in enumerate(frames(path)):
        if index == 0 and shows_contact(frame):
            raise ValueError("Start recording before the contact opens")
        if first_contact is None and shows_contact(frame):
            first_contact = index
        samples.append((title_avatar(frame), leading_edge(frame)))
        last = frame
    if last is None or first_contact is None or not shows_contact(last):
        raise ValueError("The recording must end with the contact shown beside the conversation")
    for name, values in (("title avatar", [s[0] for s in samples]),
                         ("received bubbles", [s[1] for s in samples])):
        missing = [index for index, value in enumerate(values) if value is None]
        if missing:
            raise ValueError(f"The {name} left the screen at frame {missing[0]}")
        moved = [(index, value) for index, value in enumerate(values) if abs(value - values[0]) > tolerance]
        if moved:
            index, value = max(moved, key=lambda item: abs(item[1] - values[0]))
            raise ValueError(f"The {name} moved from x={values[0]} to x={value} at frame {index}; "
                             "the conversation must only narrow from its trailing edge")
    print(f"Title avatar at x={samples[0][0]} and bubbles at x={samples[0][1]} stayed within "
          f"{tolerance} pt across {len(samples)} frames; contact appeared at frame {first_contact}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    parser.add_argument("--tolerance", type=int, default=2, help="Allowed leading-edge motion in points")
    args = parser.parse_args()
    verify(args.recording, args.tolerance)


if __name__ == "__main__":
    main()
