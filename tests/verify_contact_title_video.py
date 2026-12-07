#!/usr/bin/env python3
"""Keep the title avatar aligned with the received bubbles during contact opening/closing.

Record a landscape-left, light, default-text-size Jamie Chen conversation opening
and closing its contact. Works with both split and expanded conversations.
"""
import argparse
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
                    interior = sum(is_bubble_core(pixel(frame, xx, start + 4))
                                   for xx in range(x + 12, x + 92, 2))
                    if above and below and interior >= 32:
                        return avatar[0], x
                start = None
    raise ValueError("Received bubbles must remain visible beside the title")


def verify(path, tolerance):
    samples = [geometry(frame) for frame in frames(path)]
    if len(samples) < 30:
        raise ValueError("Record the whole opening and closing transition")
    missing = [i for i, sample in enumerate(samples) if sample is None]
    if len(missing) > 3:
        raise ValueError(f"Title avatar not measurable at frames {missing[:12]}")
    first = next(sample for sample in samples if sample is not None)
    baseline = first[0] - first[1]
    errors = [(abs(avatar - bubble - baseline), i, avatar, bubble)
              for i, sample in enumerate(samples) if sample is not None
              for avatar, bubble in [sample]]
    error, index, avatar, bubble = max(errors)
    if error > tolerance:
        raise ValueError(f"Title drifted {error} pt from the conversation at frame {index}: "
                         f"avatar={avatar}, received edge={bubble}, initial gap={baseline}")
    print(f"Title followed the conversation within {error} pt across {len(samples) - len(missing)}/{len(samples)} measurable frames")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('recording')
    parser.add_argument('--tolerance', type=float, default=6)
    args = parser.parse_args()
    try:
        verify(args.recording, args.tolerance)
    except ValueError as error:
        parser.exit(1, str(error) + '\n')
