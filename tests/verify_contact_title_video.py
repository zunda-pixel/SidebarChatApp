#!/usr/bin/env python3
"""Keep the title avatar aligned with the received bubbles during contact opening/closing.

Record Jamie Chen opening and closing in landscape-left, light appearance,
with default or extra-small text. Works in split and expanded conversations.
"""
import argparse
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


def verify_ipad_expanded(path):
    """11-inch iPad Pro, sim-use landscape-right, default text, light appearance."""
    # The white band clips the avatar first. Inspect its diameter in every
    # original frame, including the first frame of the sidebar departure.
    width, height = 400, 8
    command = [
        "ffmpeg", "-v", "error", "-noautorotate", "-i", path, "-vf",
        f"transpose=cclock,scale=1210:834,crop={width}:{height}:0:50",
        "-fps_mode", "passthrough", "-enc_time_base", "1:60000",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1",
    ]
    data = subprocess.check_output(command)
    positions = []
    sidebar_overlap = 0
    size = width * height * 3
    for start in range(0, len(data), size):
        # Use the center strip so a compressed edge pixel can't change the diameter.
        strip = data[start:start + size]
        colors = zip(strip[::3], strip[1::3], strip[2::3])
        avatar = [i % width for i, color in enumerate(colors) if is_title_avatar(color)]
        if not avatar:
            raise ValueError(f"Expanded conversation avatar missing at frame {len(positions)}")
        left = min(avatar)
        diameter = max(avatar) - left + 1
        if abs(diameter - 36) > 2:
            # The moving gray sidebar can overlap the rim. A white cut inside
            # the conversation is a different defect from that native overlap.
            neighbor = pixel(strip, width * (height // 2) + left - 5, 0)
            if not (left > 26 and 18 <= diameter < 34 and 205 <= min(neighbor) <= 240):
                raise ValueError(f"Avatar clipped inside the conversation at frame {len(positions)}")
            sidebar_overlap += 1
        positions.append(left)
    if len(positions) < 30 or positions[0] < 300 or min(positions) > 28:
        raise ValueError("Record from the expanded conversation beside the sidebar through contact opening")
    print(f"No white band across {len(positions)} frames, sidebar touched avatar in {sidebar_overlap}")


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
    parser.add_argument('--ipad-expanded', action='store_true', help=verify_ipad_expanded.__doc__)
    parser.add_argument('--tolerance', type=float, default=6)
    args = parser.parse_args()
    try:
        if args.ipad_expanded:
            verify_ipad_expanded(args.recording)
        else:
            verify(args.recording, args.tolerance)
    except ValueError as error:
        parser.exit(1, str(error) + '\n')
