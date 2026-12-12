#!/usr/bin/env python3
"""Check that the contact narrows or widens the expanded conversation only at its trailing edge.

Record the landscape iPhone Duo inner display in light appearance from the expanded conversation
until the contact inspector has settled, or with --closing from the open contact until it has
closed. The title capsule's avatar and the received bubbles' leading edge must stay in place in
every frame, and the contact picture must appear (or, with --closing, disappear) in the recording.
The contact must slide in or out through several intermediate positions rather than snapping, so
the transition is animated and follows Slow Animations. The conversation's trailing edge, read from
its outgoing bubbles, must narrow (or widen) steadily as the contact slides, without moving back,
and must still be moving while the contact is visible.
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


def contact_position(frame):
    """The leftmost column of the contact picture while it is at least partly visible."""
    columns = [x for x in range(WIDTH // 3, WIDTH, 2) for y in range(80, 260, 4) if is_avatar(pixel(frame, x, y))]
    return min(columns) if len(columns) >= 10 else None


def is_outgoing_bubble(color):
    red, green, blue = color
    return blue > 200 and red < 80 and 100 < green < 180


def conversation_edge(frame, limit):
    """The rightmost outgoing-bubble column left of the contact, or None without bubbles."""
    edges = [next((x for x in range(limit - 1, -1, -1) if is_outgoing_bubble(pixel(frame, x, y))), None)
             for y in range(80, 540, 4)]
    edges = [edge for edge in edges if edge is not None]
    return max(edges) if edges else None


def check_conversation_edge(edges, positions, closing, tolerance=6):
    """The edge must move one way only and keep moving while the contact is partly visible."""
    known = [(index, edge) for index, edge in enumerate(edges) if edge is not None]
    extreme = known[0][1]
    for index, edge in known:
        moved_back = edge < extreme - tolerance if closing else edge > extreme + tolerance
        if moved_back:
            raise ValueError(f"The conversation {'narrowed' if closing else 'widened'} from x={extreme} to "
                             f"x={edge} at frame {index}; it must only {'widen' if closing else 'narrow'}")
        extreme = max(extreme, edge) if closing else min(extreme, edge)
    start, end = known[0][1], known[-1][1]
    low, high = min(start, end) + tolerance, max(start, end) - tolerance
    moving = sum(1 for edge, position in zip(edges, positions)
                 if edge is not None and position is not None and low < edge < high)
    if moving < 3:
        raise ValueError(f"The conversation must {'widen' if closing else 'narrow'} while the contact "
                         f"slides; found {moving} frames")


def shows_contact(frame):
    return sum(
        is_avatar(pixel(frame, x, y)) for x in range(WIDTH // 2, WIDTH, 3) for y in range(80, 260, 3)
    ) >= 200


def verify(path, tolerance, closing=False, split=False):
    samples = []
    positions = []
    edges = []
    change = None
    first = last = None
    for index, frame in enumerate(frames(path)):
        shown = shows_contact(frame)
        if first is None:
            first = shown
            if first != closing:
                raise ValueError("Start recording with the contact open" if closing
                                 else "Start recording before the contact opens")
        elif change is None and shown != first:
            change = index
        if not split:
            samples.append((title_avatar(frame), leading_edge(frame)))
        position = contact_position(frame)
        positions.append(position)
        edges.append(conversation_edge(frame, position - 60 if position else WIDTH))
        last = shown
    if change is None or last == closing:
        raise ValueError("The recording must end with the contact closed" if closing
                         else "The recording must end with the contact shown beside the conversation")
    settled = next(p for p in (positions if closing else reversed(positions)) if p is not None)
    moving = {p for p in positions if p is not None and abs(p - settled) > 4}
    if len(moving) < 4:
        raise ValueError(f"The contact must slide {'out' if closing else 'in'} through intermediate "
                         f"positions; found {len(moving)}")
    check_conversation_edge(edges, positions, closing, tolerance=2 if split else 6)
    if split:
        print(f"Split conversation moved steadily across {len(edges)} frames")
        return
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
          f"{tolerance} pt across {len(samples)} frames; contact "
          f"{'closed' if closing else 'appeared'} at frame {change}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    parser.add_argument("--tolerance", type=int, default=2, help="Allowed leading-edge motion in points")
    parser.add_argument("--closing", action="store_true", help="Check closing the contact instead")
    parser.add_argument("--split", action="store_true", help="Allow the leading edge to travel with the native split")
    args = parser.parse_args()
    verify(args.recording, args.tolerance, args.closing, args.split)


if __name__ == "__main__":
    main()
