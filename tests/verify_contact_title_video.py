#!/usr/bin/env python3
"""Keep the title avatar aligned with the received bubbles during contact opening/closing.

Record Jamie Chen opening and closing in landscape-left, light appearance,
with default or extra-small text. Works in split and expanded conversations.
"""
import argparse
from collections import Counter
import subprocess
from verify_contact_video import frames, pixel, is_received_bubble


def is_title_avatar(color):
    red, green, blue = color
    return red < 150 and 70 < green < 190 and blue < 200 and green - red > 20 and blue - red > 20


def is_bubble_core(color):
    # H.264 can leave pale grey fringes at a moving bubble’s previous position.
    return is_received_bubble(color) and max(color) <= 236


def geometry(frame):
    avatar = [x for x in range(900)
              if sum(is_title_avatar(pixel(frame, x, y)) for y in range(36, 60, 2)) >= 6]
    if not avatar:
        return None
    # A blue message behind the bar can also contribute isolated teal pixels.
    width = max(x for x in avatar if x - avatar[0] < 64) - avatar[0] + 1
    # Require white above and below a bounded grey run. The inspector can dim the
    # list background to a similar grey, but that is not a message bubble.
    for x in range(0, 800):
        start = None
        for y in range(90, 540, 2):
            color = pixel(frame, x, y)
            grey = is_bubble_core(color)
            if grey:
                if start is None:
                    start = y
            elif start is not None:
                if 12 <= y - start <= 80:
                    above = any(min(pixel(frame, x, yy)) >= 248 for yy in range(max(80, start - 12), start, 2))
                    below = any(min(pixel(frame, x, yy)) >= 248 for yy in range(y, min(550, y + 12), 2))
                    # The text can cross a single scanline, especially at small sizes.
                    if above and below and any(
                        all(is_bubble_core(pixel(frame, x + dx, yy)) for dx in (4, 8, 12)) and
                        sum(is_bubble_core(pixel(frame, xx, yy)) for xx in range(x + 12, x + 92, 2)) >= 32
                        for yy in range(start, y)
                    ):
                        return avatar[0], x, width
                start = None
    raise ValueError("Received bubbles must remain visible beside the title")


def ipad_avatar_columns(path, transform, width):
    """Measure every original frame through the center of the title avatar."""
    height = 8
    command = [
        "ffmpeg", "-v", "error", "-noautorotate", "-i", path, "-vf",
        f"{transform},crop={width}:{height}:0:50",
        "-fps_mode", "passthrough", "-enc_time_base", "1:60000",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1",
    ]
    data = subprocess.check_output(command)
    size = width * height * 3
    for start in range(0, len(data), size):
        # Use the center strip so a compressed edge pixel can't change the diameter.
        strip = data[start:start + size]
        colors = zip(strip[::3], strip[1::3], strip[2::3])
        avatar = [i % width for i, color in enumerate(colors) if is_title_avatar(color)]
        if not avatar:
            raise ValueError(f"Title avatar missing at frame {start // size}")
        yield avatar


def verify_ipad_expanded(path):
    """11-inch iPad Pro, sim-use landscape-right, default text, light appearance."""
    positions = []
    for avatar in ipad_avatar_columns(path, "transpose=cclock,scale=1210:834", 400):
        left = min(avatar)
        diameter = max(avatar) - left + 1
        if abs(diameter - 36) > 2:
            raise ValueError(f"Expanded conversation avatar is {diameter} pt wide at frame {len(positions)}")
        positions.append(left)
    if len(positions) < 30 or positions[0] < 300 or min(positions) > 28:
        raise ValueError("Record from the expanded conversation beside the sidebar through contact opening")
    print(f"Expanded conversation avatar stayed visible across {len(positions)} frames")


def verify_resize_icon(path):
    # The glass remains visible even when UIKit fades out the symbol. Measure
    # only the dark strokes inside its center, away from the glass perimeter.
    command = [
        "ffmpeg", "-v", "error", "-noautorotate", "-i", path, "-vf",
        "hflip,vflip,scale=834:1210,crop=24:24:790:42",
        "-fps_mode", "passthrough", "-enc_time_base", "1:60000",
        "-pix_fmt", "gray", "-f", "rawvideo", "pipe:1",
    ]
    data = subprocess.check_output(command)
    size = 24 * 24
    if len(data) < 30 * size:
        raise ValueError("Record the resize in light appearance")
    for frame, start in enumerate(range(0, len(data), size)):
        # Allow the lighter pressed state while requiring both arrowheads to remain visible.
        pixels = data[start:start + size]
        for corner in (0, 12):
            ink = sum(pixels[y * 24 + x] < 128
                      for y in range(corner, corner + 12)
                      for x in range(corner, corner + 12))
            if ink < 20:
                raise ValueError(f"Resize symbol faded out at frame {frame}")
    print(f"Resize symbol visible across {len(data) // size} frames")


def verify_ipad_resize(path):
    """11-inch iPad Pro, portrait-upside-down, half-width list, expand then restore."""
    positions = []
    for columns in ipad_avatar_columns(path, "hflip,vflip,scale=834:1210", 540):
        # Exclude isolated compression artifacts and measure the leading rim.
        rim = [x for x, count in Counter(columns).items() if count >= 4]
        if not rim:
            raise ValueError(f"Missing avatar rim at frame {len(positions)}")
        positions.append(min(rim))
    # The avatar sits 26 pt inside the conversation, with or without the 417 pt list.
    if not positions or any(abs(x - 443) > 2 for x in (positions[0], positions[-1])):
        raise ValueError("Start and finish beside the half-width conversation list")
    if abs(min(positions) - 26) > 2:
        raise ValueError("Expand the conversation fully before restoring the list")
    turn = positions.index(min(positions))
    for i, (left, right) in enumerate(zip(positions, positions[1:])):
        travel = left - right if i < turn else right - left
        # At 60 fps the 0.3 s ease-in-out travels about 40 pt per frame at peak.
        if not -2 <= travel <= 60:
            raise ValueError(f"Avatar reversed or jumped at frame {i}: {left} -> {right} pt")
    verify_resize_icon(path)
    print(f"Continuous expansion and restoration across {len(positions)} frames")


def verify(path, tolerance):
    samples = [geometry(frame) for frame in frames(path)]
    if len(samples) < 30:
        raise ValueError("Record the whole opening and closing transition")
    missing = [i for i, sample in enumerate(samples) if sample is None]
    if len(missing) > 3:
        raise ValueError(f"Title avatar not measurable at frames {missing[:12]}")
    first = next(sample for sample in samples if sample is not None)
    for i, sample in enumerate(samples):
        if sample and abs(sample[2] - first[2]) > 2:
            raise ValueError(f"Title avatar width changed from {first[2]} to {sample[2]} pt at frame {i}")
    baseline = first[0] - first[1]
    errors = [(abs(avatar - bubble - baseline), i, avatar, bubble)
              for i, sample in enumerate(samples) if sample is not None
              for avatar, bubble, _ in [sample]]
    error, index, avatar, bubble = max(errors)
    if error > tolerance:
        raise ValueError(f"Title drifted {error} pt from the conversation at frame {index}: "
                         f"avatar={avatar}, received edge={bubble}, initial gap={baseline}")
    print(f"Title followed the conversation within {error} pt across {len(samples) - len(missing)}/{len(samples)} measurable frames")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('recording')
    parser.add_argument('--ipad-resize', action='store_true', help=verify_ipad_resize.__doc__)
    parser.add_argument('--ipad-expanded', action='store_true', help=verify_ipad_expanded.__doc__)
    parser.add_argument('--tolerance', type=float, default=6)
    args = parser.parse_args()
    try:
        if args.ipad_resize:
            verify_ipad_resize(args.recording)
        elif args.ipad_expanded:
            verify_ipad_expanded(args.recording)
        else:
            verify(args.recording, args.tolerance)
    except ValueError as error:
        parser.exit(1, str(error) + '\n')
