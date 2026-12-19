#!/usr/bin/env python3
"""Check an iPhone Duo timestamp reveal against the settled sim-use outline."""
import argparse
import json
from pathlib import Path
import statistics
import subprocess

from verify import LATEST_MESSAGE, require


def verify(video, outline):
    data = json.loads(outline.read_text())["data"]
    screen = data["screen"]
    width, height = round(screen["width"]), round(screen["height"])
    message = next(entry["frame"] for entry in data["entries"]
                   if entry.get("label") == LATEST_MESSAGE and entry.get("value") == "Sent")
    composer = next(entry["frame"] for entry in data["entries"]
                    if entry.get("label") == "Message" and entry["role"] == "TextArea")
    left = max(round(composer["x"]), round(message["x"]) - 90)
    composer_right = round(composer["x"] + composer["width"])
    right = width if width < height else min(width, composer_right + 4)
    top = round(message["y"] + message["height"] / 2) - 15
    crop_width, crop_height = right - left, 30
    orientation = "transpose=clock:passthrough=landscape," if width > height else ""
    filters = f"{orientation}scale={width}:{height},crop={crop_width}:{crop_height}:{left}:{top},format=rgb24"
    frame_size = crop_width * crop_height * 3

    observations = []
    command = ["ffmpeg", "-v", "error", "-i", str(video), "-vf", filters, "-f", "rawvideo", "pipe:1"]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        while frame := process.stdout.read(frame_size):
            require(len(frame) == frame_size, "Incomplete timestamp recording frame")
            columns = []
            for x in range(crop_width):
                offset = 3 * (crop_width * 7 + x)
                red, green, blue = frame[offset:offset + 3]
                if green - red > 40 and blue - green > 25:
                    columns.append(x)
            require(len(columns) >= 24, "Keep the outgoing bubble at the same height during the reveal")
            edge = columns[-1]

            # The revealed time is neutral text in the space vacated by the blue bubble.
            strokes_by_column = []
            for x in range(edge + 4, crop_width):
                background = sum(frame[3 * x:3 * x + 3])
                strokes = 0
                for y in range(7, 23):
                    offset = 3 * (y * crop_width + x)
                    color = frame[offset:offset + 3]
                    strokes += max(color) - min(color) < 24 and abs(sum(color) - background) >= 45
                strokes_by_column.append((x, strokes))
            time_right = next((x for x, strokes in reversed(strokes_by_column) if strokes >= 2), 0)
            observations.append((edge, sum(strokes for _, strokes in strokes_by_column), time_right))
        require(process.wait() == 0, "Could not decode the timestamp recording")

    require(len(observations) >= 60, "Record the whole drag and release at 60 fps")
    resting = statistics.median(edge for edge, _, _ in observations[:12])
    require(abs(left + resting - composer_right) <= 12, "Begin recording with the outgoing bubble at its resting edge")
    revealed = [strokes for edge, strokes, _ in observations if resting - edge >= 24]
    peak_strokes = max(revealed, default=0)
    require(len(revealed) >= 8 and peak_strokes >= 18,
            "Show time text beside the shifted outgoing message while dragging")
    intermediate = {edge for edge, _, _ in observations if 3 <= resting - edge < 24}
    require(len(intermediate) >= 4, "Follow the drag through intermediate positions")
    require(all(abs(edge - resting) <= 2 for edge, _, _ in observations[-12:]),
            "Return the outgoing bubble to its original position after release")

    farthest = min(edge for edge, _, _ in observations)
    full = [(index, x) for index, (edge, strokes, x) in enumerate(observations)
            if edge <= farthest + 2 and strokes >= peak_strokes * 0.8]
    require(full, "Capture the time text at its fully revealed position")
    time_right = statistics.median(x for _, x in full)

    def time_moves_toward_edge(frames):
        return any(farthest + 8 <= edge <= resting - 18 and strokes >= max(18, peak_strokes * 0.2)
                   and x >= time_right + 4 for edge, strokes, x in frames)

    require(time_moves_toward_edge(observations[:full[0][0]]), "Move the time text in from the trailing edge")
    require(time_moves_toward_edge(observations[full[-1][0] + 1:]), "Move the time text back toward the trailing edge")
    print(f"Timestamp reveal verified across {len(observations)} frames.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video", type=Path)
    parser.add_argument("outline", type=Path)
    arguments = parser.parse_args()
    verify(arguments.video, arguments.outline)
