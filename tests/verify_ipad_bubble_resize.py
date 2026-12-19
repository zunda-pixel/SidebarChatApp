#!/usr/bin/env python3
"""Check Jamie Chen's latest bubble during iPad expansion at the bottom of the chat."""
import argparse
import subprocess


def verify(path):
    # 11-inch iPad Pro, portrait-upside-down. The newest outgoing bubble is
    # one line at either width and should stay anchored above the composer.
    width, height = 360, 64
    command = [
        "ffmpeg", "-v", "error", "-noautorotate", "-i", path, "-vf",
        f"hflip,vflip,scale=834:1210,crop={width}:{height}:464:1072",
        "-fps_mode", "passthrough", "-enc_time_base", "1:60000",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1",
    ]
    data = subprocess.check_output(command)
    size = width * height * 3
    if len(data) < 30 * size:
        raise ValueError("Record the complete expansion")
    for frame, start in enumerate(range(0, len(data), size)):
        strip = data[start:start + size]
        blue = [i for i, (r, g, b) in enumerate(zip(strip[::3], strip[1::3], strip[2::3]))
                if r < 80 and g > 85 and b > 210]
        if not blue:
            raise ValueError(f"Missing newest bubble at frame {frame}")
        left = min(i % width for i in blue)
        bounds = (left, blue[0] // width, blue[-1] // width)
        if frame == 0:
            initial = bounds
        if any(abs(a - b) > 2 for a, b in zip(bounds, initial)):
            raise ValueError(f"Newest bubble changed at frame {frame}: {initial} -> {bounds}")
    print(f"Newest bubble stayed in place for {len(data) // size} frames")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    args = parser.parse_args()
    try:
        verify(args.recording)
    except ValueError as error:
        parser.exit(1, str(error) + "\n")
