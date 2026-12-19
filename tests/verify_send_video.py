#!/usr/bin/env python3
"""Check outgoing bubble separation and trailing-edge drawing during Send.

Use one second around the first landscape send in --chat-inputs, at default
text size and blue tint on the unfolded Duo. The previous bubble has two lines;
the new one has one. With --right-edge, capture a single-line Test bubble's
approach and rebound through settling. See the sending-bubble procedure.
"""
import argparse
import subprocess
import statistics


def blue_pixels(frame):
    return {index for index in range(len(frame) // 3)
            if frame[index * 3 + 2] - frame[index * 3] > 75
            and frame[index * 3 + 2] - frame[index * 3 + 1] > 30}


def verify_right_edge(path, start, landscape_right=False, duration=0.5):
    width, height = 90, 50
    rotation = 2 if landscape_right else 1
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-ss", str(start), "-i", path, "-t", str(duration),
        "-vf", f"transpose={rotation},fps=60,scale=950:668,crop=90:50:800:540,format=rgb24",
        "-f", "rawvideo", "pipe:1",
    ])
    frame_size = width * height * 3
    edges = []
    for offset in range(0, len(raw), frame_size):
        pixels = blue_pixels(raw[offset:offset + frame_size])
        if not pixels:
            continue
        right = max(index % width for index in pixels)
        bubble_height = max(index // width for index in pixels) - min(index // width for index in pixels) + 1
        if right < 60 or not 35 <= bubble_height <= 43:
            continue
        edge_height = sum(index % width == right for index in pixels)
        edges.append((right, edge_height))
    if len(edges) < 15:
        raise RuntimeError("Capture the complete single-line bubble approaching its trailing edge")
    settled_right = statistics.median(right for right, _ in edges[-10:])
    settled_height = statistics.median(span for _, span in edges[-10:])
    peak_right = max(right for right, _ in edges)
    peak_height = max(span for right, span in edges if right >= settled_right - 1)
    if max(right for right, _ in edges[-10:]) - min(right for right, _ in edges[-10:]) > 1:
        raise RuntimeError("Include the settled bubble at the end of the checked interval")
    if peak_right - settled_right < 1:
        raise RuntimeError("The rightward bounce is clipped at the settled bubble edge")
    if peak_height > settled_height + 6:
        raise RuntimeError("The bubble's rounded right edge is flattened during the bounce")
    print(f"Rightward bounce remains visible: {peak_right - settled_right:g} pt beyond the settled edge.")


def verify(path, start, landscape_right=False):
    width, height = 467, 150
    frame_size = width * height * 3
    rotation = 2 if landscape_right else 1
    command = [
        "ffmpeg", "-v", "error", "-ss", str(start), "-i", path, "-t", "1",
        "-vf", f"transpose={rotation},fps=60,scale=950:668,crop=467:150:400:450,format=rgb24",
        "-f", "rawvideo", "pipe:1",
    ]
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    count = 0
    try:
        while frame := process.stdout.read(frame_size):
            if len(frame) != frame_size:
                raise RuntimeError("Incomplete video frame")
            blue = blue_pixels(frame)
            has_new_bubble = False
            while blue:
                seed = blue.pop()
                pending = [seed]
                left = right = seed % width
                top = bottom = seed // width
                area = 0
                while pending:
                    index = pending.pop()
                    x, y = index % width, index // width
                    area += 1
                    left, right = min(left, x), max(right, x)
                    top, bottom = min(top, y), max(bottom, y)
                    neighbors = (index - width, index + width,
                                 index - 1 if x else -1, index + 1 if x < width - 1 else -1)
                    for neighbor in neighbors:
                        if neighbor in blue:
                            blue.remove(neighbor)
                            pending.append(neighbor)
                if right - left > 150 and 12 <= bottom - top <= 50 and area > 500:
                    has_new_bubble = True
                # A one-line bubble is at most 44 pt tall at the initial 1.15 scale.
                # The two-line predecessor is only 117 pt wide. A connected blue
                # region larger in both dimensions means the two bubbles merged.
                if right - left > 150 and bottom - top > 50 and area > 500:
                    raise RuntimeError(f"Outgoing bubbles overlap at {start + count / 60:.3f}s")
            if count == 0:
                initially_visible = has_new_bubble
            finally_visible = has_new_bubble
            count += 1
        stderr = process.stderr.read().decode()
        if process.wait() or count < 30:
            raise RuntimeError(stderr or "Expected at least half a second of video")
        if initially_visible or not finally_visible:
            raise RuntimeError("Choose a start just before Send so the new bubble enters during the checked second")
    finally:
        if process.poll() is None:
            process.terminate()
        process.communicate()
    print(f"Outgoing bubbles remain separate in {count} frames starting at {start:.3f}s.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video")
    parser.add_argument("--start", type=float, required=True, help="Time just before Send, or before the right-edge rebound")
    parser.add_argument("--landscape-right", action="store_true")
    parser.add_argument("--right-edge", action="store_true", help="Check a single-line bubble's rightward rebound")
    parser.add_argument("--duration", type=float, default=0.5, help="Right-edge check duration; include the settled frames")
    args = parser.parse_args()
    if args.right_edge:
        verify_right_edge(args.video, args.start, args.landscape_right, args.duration)
    else:
        verify(args.video, args.start, args.landscape_right)
