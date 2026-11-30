#!/usr/bin/env python3
"""Check a recording of selecting or deselecting sample chat 5 on a light iPhone Duo."""
import argparse
import subprocess

WIDTH = 760
HEIGHT = 535
FPS = 30
# In this device setup the vertical toolbar starts at x=867 of 951 points.
CONTENT_RIGHT = round(WIDTH * 867 / 951)


def frames(path):
    # Rotate raw sim-use captures and preserve recordings already oriented as landscape.
    command = [
        "ffmpeg", "-v", "error", "-i", path, "-vf",
        f"transpose=clock:passthrough=landscape,scale={WIDTH}:{HEIGHT},fps={FPS}",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1",
    ]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        while frame := process.stdout.read(WIDTH * HEIGHT * 3):
            if len(frame) != WIDTH * HEIGHT * 3:
                raise ValueError("Incomplete video frame")
            yield frame
        if process.wait():
            raise ValueError("Could not decode the recording")


def list_edge(frame):
    # The tinted fifth row reaches the divider. Sample below the row's text.
    y = 269
    for x in range(WIDTH - 1, WIDTH // 3, -1):
        index = (y * WIDTH + x) * 3
        red, green, blue = frame[index:index + 3]
        if blue - red >= 16 and green - red >= 8:
            return x + 1
    return None


def ink_bounds(frame, left, right, top, bottom, threshold):
    points = []
    for y in range(top, bottom):
        for x in range(left, right):
            index = (y * WIDTH + x) * 3
            if max(frame[index:index + 3]) < threshold:
                points.append((x, y))
    if not points:
        return None
    return (min(x for x, _ in points), max(x for x, _ in points),
            min(y for _, y in points), max(y for _, y in points))


def measure(frame, edge):
    title = ink_bounds(frame, edge, min(edge + 190, CONTENT_RIGHT), 27, 50, 170)
    preview = ink_bounds(frame, edge + 20, min(edge + 340, CONTENT_RIGHT), 260, 307, 218)
    return title, preview


def verify(path):
    measured = []
    for index, frame in enumerate(frames(path)):
        edge = list_edge(frame)
        if edge is not None:
            measured.append((index, edge, *measure(frame, edge)))
    if not measured:
        raise ValueError("No highlighted fifth row found in the recording")
    _, final_edge, final_title, final_preview = measured[-1]
    if not final_title or not final_preview:
        raise ValueError("The final detail must show both title and preview")

    title_checks = 0
    preview_checks = 0
    errors = []
    previous_title_x = WIDTH
    for index, edge, title, preview in measured:
        if edge <= final_edge + 6:
            continue
        timestamp = f"{index / FPS:.2f}s"
        if final_title[1] + edge - final_edge < 655:
            title_checks += 1
            if not title or abs((title[1] - title[0]) - (final_title[1] - final_title[0])) > 6:
                errors.append(f"{timestamp}: the title is clipped")
            else:
                if title[0] > previous_title_x + 3:
                    errors.append(f"{timestamp}: the title moves back to the right")
                previous_title_x = title[0]
        if final_preview[1] + edge - final_edge < CONTENT_RIGHT - 7:
            preview_checks += 1
            if not preview or abs(preview[0] - edge - (final_preview[0] - final_edge)) > 8:
                errors.append(f"{timestamp}: the preview shifts relative to the pane")
            if preview and abs((preview[1] - preview[0]) - (final_preview[1] - final_preview[0])) > 6:
                errors.append(f"{timestamp}: the visible preview width changes")
            if preview and any(abs(preview[i] - final_preview[i]) > 3 for i in (2, 3)):
                errors.append(f"{timestamp}: the preview moves vertically")
    if not title_checks or not preview_checks:
        errors.append("Too few intermediate frames. Record at 60 fps with Slow Animations enabled.")
    if errors:
        raise ValueError("\n".join(errors))
    print(f"Selection slide passed ({title_checks} title and {preview_checks} preview frames).")


def verify_deselection(path):
    def toolbar_pixels(frame):
        # Stay below the clock and above the status icon.
        return b"".join(
            frame[(y * WIDTH + CONTENT_RIGHT + 2) * 3:((y + 1) * WIDTH) * 3:3]
            for y in range(38, 46)
        )

    visible = []
    cleared_frames = 0
    toolbar_overlap = None
    reappearance = None
    for index, frame in enumerate(frames(path)):
        if index == 0:
            original_title = ink_bounds(frame, WIDTH * 2 // 5, CONTENT_RIGHT, 31, 47, 125)
            if not original_title:
                raise ValueError("Start with the detail title visible in the settled split view.")
            original_toolbar = toolbar_pixels(frame)

        darker_pixels = sum(
            pixel < 180 and pixel < original - 45
            for pixel, original in zip(toolbar_pixels(frame), original_toolbar)
        )
        if darker_pixels >= 6 and toolbar_overlap is None:
            toolbar_overlap = index

        # The list title stays to the left of the original detail title.
        title = ink_bounds(frame, original_title[0] - 3, CONTENT_RIGHT, 31, 47, 125)
        if title:
            if cleared_frames >= 2 and reappearance is None:
                reappearance = index
            visible.append((index, title))
            cleared_frames = 0
        elif visible:
            cleared_frames += 1

    if toolbar_overlap is not None:
        raise ValueError(f"{toolbar_overlap / FPS:.2f}s: detail title overlaps the vertical toolbar")
    if reappearance is not None:
        raise ValueError(f"{reappearance / FPS:.2f}s: detail title reappears after clearing")
    if not visible or cleared_frames < FPS // 2:
        raise ValueError("Record from the settled selection through at least half a second after deselection.")

    distinct_positions = {title[0] for _, title in visible}
    if len(distinct_positions) < 4:
        raise ValueError("Too few title positions. Record with Slow Animations enabled.")
    for (_, previous), (index, title) in zip(visible, visible[1:]):
        if title[0] < previous[0] - 3:
            raise ValueError(f"{index / FPS:.2f}s: detail title moves back to the left")

    last_index, last_title = visible[-1]
    if last_title[0] < CONTENT_RIGHT - 10:
        raise ValueError(f"{last_index / FPS:.2f}s: detail title disappears before reaching the content edge")
    print(f"Deselection slide passed. Last visible title frame: {last_index / FPS:.2f}s.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video", help="MP4 recording from before the tap through the settled state")
    parser.add_argument("--deselection", action="store_true", help="check the outgoing detail title")
    args = parser.parse_args()
    try:
        (verify_deselection if args.deselection else verify)(args.video)
    except ValueError as error:
        raise SystemExit(str(error)) from error
