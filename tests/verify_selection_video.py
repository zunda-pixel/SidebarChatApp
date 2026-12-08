#!/usr/bin/env python3
"""Check a recording of selecting or deselecting sample chat 5 on a light iPhone Duo."""
import argparse
import subprocess

WIDTH = 760
HEIGHT = 535
FPS = 30
# In this device setup the vertical toolbar starts at x=867 of 951 points.
CONTENT_RIGHT = round(WIDTH * 867 / 951)


def frames(path, fps=FPS):
    # Rotate raw sim-use captures and preserve recordings already oriented as landscape.
    command = [
        "ffmpeg", "-v", "error", "-i", path, "-vf",
        f"transpose=clock:passthrough=landscape,scale={WIDTH}:{HEIGHT},fps={fps}",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1",
    ]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        while frame := process.stdout.read(WIDTH * HEIGHT * 3):
            if len(frame) != WIDTH * HEIGHT * 3:
                raise ValueError("Incomplete video frame")
            yield frame
        if process.wait():
            raise ValueError("Could not decode the recording")


def row_sample_y(row):
    # Unscrolled Duo, default text size: row frames start at 82 + 87 * (row - 1) pt.
    return round((116 + 87 * (row - 1)) * HEIGHT / 669)


def list_edge(frame, row=None):
    # The opening procedure selects row 5, at the top of the unscrolled list.
    sample_lines = (row_sample_y(row or 5),)
    for y in sample_lines:
        if not 0 <= y < HEIGHT:
            continue
        start = None
        for x in range(WIDTH):
            index = (y * WIDTH + x) * 3
            red, green, blue = frame[index:index + 3]
            if blue - red >= 16 and green - red >= 8:
                if start is None:
                    start = x
            elif start is not None:
                # The list highlight starts before the detail's blue bubbles.
                if start < WIDTH // 3 and x - start >= 100 and x > WIDTH // 3:
                    # The single-selection background ends 20 pt inside the list.
                    return x + round(20 * WIDTH / 951)
                start = None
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


def measure(frame, edge, relative_to_title=False):
    title = ink_bounds(frame, edge, min(edge + 190, CONTENT_RIGHT), 27, 50, 170)
    # On a sidebar reversal the detail and list have independent trajectories.
    # A list-relative crop cuts off the incoming message even when it fits onscreen.
    reference = title[0] if relative_to_title and title else edge
    leading = 3 if relative_to_title else 19
    message = ink_bounds(frame, reference + leading, min(reference + 230, CONTENT_RIGHT), 84, 104, 140)
    return title, message



def measure_reversal(frame, edge):
    # The transparent bar can show gray message text behind the title. Locate
    # the incoming pane from its received bubble, then its teal title avatar.
    # This excludes an outgoing title and Select while the new title is offscreen.
    start = None
    leading = None
    for x in range(WIDTH // 3, CONTENT_RIGHT):
        gray = 0
        for y in range(88, 104):
            pixel = (y * WIDTH + x) * 3
            red, green, blue = frame[pixel:pixel + 3]
            gray += 175 < red < 245 and abs(red - green) < 8 and abs(green - blue) < 8
        if gray >= 5:
            if start is None:
                start = x
            if x - start >= 20:
                leading = start
                break
        else:
            start = None
    if leading is None:
        return measure(frame, edge, relative_to_title=True)
    avatar = []
    for x in range(max(WIDTH // 3, leading - 15), min(leading + 50, CONTENT_RIGHT)):
        teal = 0
        for y in range(29, 48):
            pixel = (y * WIDTH + x) * 3
            red, green, blue = frame[pixel:pixel + 3]
            teal += red < 110 and green - red > 20 and blue - red > 25 and abs(blue - green) < 45
        if teal >= 4:
            avatar.append(x)
    message = ink_bounds(frame, leading + 3, min(leading + 230, CONTENT_RIGHT), 84, 104, 140)
    if not avatar:
        # Older regression fixtures use a plain title without an avatar.
        return ink_bounds(frame, leading, min(leading + 150, CONTENT_RIGHT), 33, 46, 170), message
    left, right = avatar[0], avatar[-1]
    name = ink_bounds(frame, right + 2, min(left + 150, CONTENT_RIGHT), 33, 46, 170)
    return (left, name[1] if name else right, 33, 45), message


def divider_x(frame, edge):
    # Find the vertical divider near the selected row's trailing edge,
    # above the navigation title and the rows.
    def contrast(x):
        return sum(frame[(y * WIDTH + x - 3) * 3] - frame[(y * WIDTH + x) * 3]
                   for y in range(5, 24))

    x = max(range(edge - 3, min(edge + 8, WIDTH - 1)), key=contrast)
    return x if contrast(x) >= 57 else None


def header_ink_rows(path, fps=FPS):
    # One bitmask of dark header pixels per line, for every frame.
    rows = []
    last = None
    for frame in frames(path, fps):
        frame_rows = []
        for y in range(31, 46):
            pixels = frame[y * WIDTH * 3:(y + 1) * WIDTH * 3]
            frame_rows.append(sum(1 << x for x in range(WIDTH) if max(pixels[x * 3:x * 3 + 3]) < 130))
        rows.append(frame_rows)
        last = frame
    return rows, last


def template_positions(rows, left, right):
    # Find the last frame's ink between `left` and `right` in each frame.
    width = right - left + 1
    mask = (1 << width) - 1
    template = [(row >> left) & mask for row in rows[-1]]
    max_difference = sum(row.bit_count() for row in template) * 0.55
    positions = []
    for frame_rows in rows:
        difference, x = min(
            (sum((((row >> x) & mask) ^ sample).bit_count() for row, sample in zip(frame_rows, template)), x)
            for x in range(WIDTH // 6, WIDTH - width + 1)
        )
        positions.append((x, x + width - 1) if difference <= max_difference else None)
    return positions


def select_positions(path, fps=FPS, settled_range=None, rows=None):
    # Match the settled Select label against each frame, independently of the glass fill.
    # `settled_range` is the horizontal span, in points, that holds Select in the last frame.
    rows, frame = rows or header_ink_rows(path, fps)
    if not rows:
        raise ValueError("Record the tiled sidebar opening at 60 fps.")
    left, right = (
        (CONTENT_RIGHT - 85, CONTENT_RIGHT - 8) if settled_range is None
        else (round(WIDTH * settled_range[0] / 951), round(WIDTH * settled_range[1] / 951))
    )
    settled = ink_bounds(frame, left, right, 31, 46, 130)
    if not settled:
        raise ValueError("End with Select visible and the tiled sidebar open.")
    left, right, _, _ = settled
    return template_positions(rows, left, right)


def verify_select_button(path):
    positions = select_positions(path)
    final_x = positions[-1][0]
    previous_x = None
    moving_positions = set()
    for index, position in enumerate(positions):
        if position is None:
            raise ValueError(f"{index / FPS:.2f}s: Select is obscured during the slide")
        x, _ = position
        if x > final_x + 2 or (previous_x is not None and x < previous_x - 2):
            raise ValueError(f"{index / FPS:.2f}s: Select moves past its settled position or moves back left")
        moving_positions.add(x)
        previous_x = x
    if len(moving_positions) < 4 or final_x - positions[0][0] < 100:
        raise ValueError("Record from settled split view through the tiled sidebar opening.")
    print(f"Select button slide passed ({len(positions)} frames).")


def verify_reversal(path):
    # Deselect a conversation and tap a row while the tiled sidebar opens, so UIKit reverses
    # the sidebar in flight. Select must stay whole and glide with the list: no frame may
    # lose the label or jump it sideways when the reversal starts. The incoming detail title
    # must not be covered by the list column.
    fps = 60
    rows, last = header_ink_rows(path, fps)
    positions = select_positions(path, fps, settled_range=(290, 390), rows=(rows, last))
    # A spring step at 60 fps stays within a few points; the reversal snap moved Select ~30 pt.
    limit = round(WIDTH * 12 / 951)
    errors = []
    # Deselect a conversation with a longer name than the one tapped during the transition, so
    # any detail title narrower than the final one is a covered title.
    def title_bounds(frame_rows, select):
        ink = [x for x in range(select[1] + 8, CONTENT_RIGHT)
               if any(row >> x & 1 for row in frame_rows[2:13])]
        return (ink[0], ink[-1]) if ink else None

    final_title = title_bounds(rows[-1], positions[-1])
    if not final_title:
        raise ValueError("End with the selected conversation's title settled in split view.")
    final_width = final_title[1] - final_title[0]
    clock_margin = round(WIDTH * 15 / 951)
    titled = 0
    for index, (frame_rows, select) in enumerate(zip(rows, positions)):
        title = select and title_bounds(frame_rows, select)
        if not title or title[1] >= CONTENT_RIGHT - clock_margin:
            continue
        titled += 1
        if title[1] - title[0] < final_width - 3:
            errors.append(f"{index / fps:.2f}s: the detail title is clipped "
                          f"({title[1] - title[0]} of {final_width} px)")
    if titled < 8:
        raise ValueError("Record the detail title beside the list through the reversal.")
    previous = None
    moved = set()
    for index, position in enumerate(positions):
        if position is None:
            errors.append(f"{index / fps:.2f}s: Select is clipped or hidden")
            previous = None
            continue
        x = position[1]
        moved.add(x)
        if previous is not None and abs(x - previous) > limit:
            errors.append(f"{index / fps:.2f}s: Select jumps {x - previous:+d} px in one frame")
        previous = x
    if len(moved) < 8:
        raise ValueError("Record from the settled split view through the reversed sidebar settling.")
    if errors:
        raise ValueError("\n".join(errors))
    print(f"Reversal passed ({len(positions)} frames, {len(moved)} Select positions).")


def sidebar_width(frame):
    # Below its controls the tiled sidebar is a continuous blue-gray area at the
    # window's leading edge. Row avatars farther right can have the same color test.
    width = 0
    for x in range(4, WIDTH // 3):
        pixel = (450 * WIDTH + x) * 3
        if not (frame[pixel] < 244 and frame[pixel + 2] - frame[pixel] >= 4):
            break
        width = x + 1
    return width


def verify(path, row=None, interrupted=False):
    measured = []
    widest_sidebar = 0
    for index, frame in enumerate(frames(path)):
        if interrupted:
            widest_sidebar = max(widest_sidebar, sidebar_width(frame))
        edge = list_edge(frame, row)
        if edge is not None:
            measured.append((index, edge, divider_x(frame, edge), *(measure_reversal(frame, edge) if interrupted else measure(frame, edge))))
    if not measured:
        raise ValueError("No highlighted target row found in the recording")
    if interrupted and not 0 < widest_sidebar < round(WIDTH * 280 / 951) - 5:
        raise ValueError("The recording must show the tiled sidebar reversing before fully opening")
    _, final_edge, final_divider, final_title, final_message = measured[-1]
    if final_divider is None or not final_title or not final_message:
        raise ValueError("The final detail must show the divider, title and message")

    title_checks = 0
    divider_checks = 0
    message_checks = 0
    errors = []
    previous_title_x = WIDTH
    previous_message_x = None
    for index, edge, divider, title, message in measured:
        if edge <= final_edge + 6:
            continue
        timestamp = f"{index / FPS:.2f}s"
        if final_title[1] + edge - final_edge < 655:
            title_checks += 1
            if not title or abs((title[1] - title[0]) - (final_title[1] - final_title[0])) > 6:
                errors.append(f"{timestamp}: the title is clipped")
            else:
                # The thin separator can disappear into video compression on a
                # subpixel frame. Its layout edge is also marked by the row tint.
                reference = edge
                if divider is not None:
                    divider_checks += 1
                    if abs(divider - edge) > 3:
                        errors.append(f"{timestamp}: the divider is detached from the list")
                    reference = divider
                if not interrupted and abs(title[0] - reference - (final_title[0] - final_divider)) > 3:
                    errors.append(f"{timestamp}: the title changes spacing from the divider")
                # Before its velocity reverses, the pane can still coast right.
                # Reject title motion beyond that pane motion at the same 3 px limit.
                pane_step = (max(0, message[0] - previous_message_x)
                             if interrupted and message and previous_message_x is not None else 0)
                if title[0] > previous_title_x + pane_step + 3:
                    errors.append(f"{timestamp}: the title moves back to the right")
                previous_title_x = title[0]
                previous_message_x = message[0] if message else None
        # In a reversal follow the incoming detail's title, not the departing list.
        if interrupted and not title:
            continue
        message_reference = title[0] if interrupted else edge
        final_reference = final_title[0] if interrupted else final_edge
        if final_message[1] + message_reference - final_reference < CONTENT_RIGHT - 7:
            message_checks += 1
            if not message or abs(message[0] - message_reference - (final_message[0] - final_reference)) > 8:
                errors.append(f"{timestamp}: the message shifts relative to the pane")
            if message and abs((message[1] - message[0]) - (final_message[1] - final_message[0])) > 6:
                errors.append(f"{timestamp}: the visible message width changes")
            if message and any(abs(message[i] - final_message[i]) > 3 for i in (2, 3)):
                errors.append(f"{timestamp}: the message moves vertically")
    # clearConversation fades the divider out before a reversal. Its settled line
    # is required above; a visible moving line is checked whenever one is detected.
    if not title_checks or not message_checks or (not interrupted and not divider_checks):
        errors.append("Too few intermediate frames. Record at 60 fps with Slow Animations enabled.")
    if errors:
        raise ValueError("\n".join(errors))
    print(f"Selection slide passed ({title_checks} title, {divider_checks} divider and {message_checks} message frames).")


def verify_title_settle(path):
    # Open a conversation from the full-width list. The detail title must arrive at its
    # settled position without passing it and drifting back once the panes stop.
    positions = []
    final = None
    for index, frame in enumerate(frames(path)):
        # Right of the settled Select button and left of the clock.
        bounds = ink_bounds(frame, round(WIDTH * 0.42), CONTENT_RIGHT, 27, 50, 170)
        positions.append(bounds)
        final = bounds
    if not final or final[0] > WIDTH // 2:
        raise ValueError("End with the opened conversation's title settled in split view.")
    width = final[1] - final[0]
    # Frames that show the whole title by itself, from its first arrival near the end position.
    arrived = [(index, bounds[0]) for index, bounds in enumerate(positions)
               if bounds and abs((bounds[1] - bounds[0]) - width) <= 3 and bounds[0] < final[0] + 40]
    if len(arrived) < FPS // 2:
        raise ValueError("Record from the full-width list through at least half a second after the open.")
    errors = []
    reached = False
    for index, x in arrived:
        timestamp = f"{index / FPS:.2f}s"
        if x < final[0] - 3:
            errors.append(f"{timestamp}: the title passes its settled position by {final[0] - x} px")
        if abs(x - final[0]) <= 3:
            reached = True
        elif reached:
            errors.append(f"{timestamp}: the title leaves its settled position after arriving")
    if errors:
        raise ValueError("\n".join(errors))
    print(f"Title settle passed ({len(arrived)} frames at the settled title width).")


def verify_sidebar_entry(path):
    # Open a conversation while the tiled sidebar is visible. As the detail enters under the
    # vertical toolbar, each incoming bubble must appear once. A second copy of the bubble,
    # drawn offset vertically, shows up as a gray run taller than one bubble.
    def gray(frame, x, y):
        index = (y * WIDTH + x) * 3
        red, green, blue = frame[index:index + 3]
        return 205 <= red <= 240 and abs(red - green) < 6 and abs(green - blue) < 8

    # Left of the toolbar buttons, from below the status bar to the third message row.
    columns = range(round(WIDTH * 870 / 951), round(WIDTH * 906 / 951), 2)
    rows = range(round(HEIGHT * 45 / 669), round(HEIGHT * 200 / 669))
    bubble_height = round(HEIGHT * 38 / 669)
    limit = round(HEIGHT * 50 / 669)
    # The copy lasts only a few frames, so keep every frame of a 60 fps recording.
    fps = 60
    seen = 0
    errors = []
    for index, frame in enumerate(frames(path, fps)):
        tallest = 0
        for x in columns:
            run = 0
            for y in rows:
                run = run + 1 if gray(frame, x, y) else 0
                tallest = max(tallest, run)
        if tallest >= bubble_height - 4:
            seen += 1
        if tallest > limit:
            errors.append(f"{index / fps:.2f}s: a bubble is drawn twice ({tallest} px of bubble fill)")
    if errors:
        raise ValueError("\n".join(errors))
    # The pane crosses the toolbar in a few frames.
    if seen < 2:
        raise ValueError("Record the detail entering with the tiled sidebar visible and keep the settled view.")
    print(f"Sidebar entry passed ({seen} frames with an incoming bubble under the toolbar).")


def verify_divider_entry(path, row=None):
    # Open the first conversation after launch while the tiled sidebar is visible. The divider
    # belongs to the list's trailing edge, which only moves left toward its settled position.
    # A full-height hairline left of that position is the divider travelling in from the
    # leading edge of the screen. The divider also stays outside the selected row's highlight,
    # which ends before the list edge.
    center = row_sample_y(row or 2)
    highlight_lines = range(center - 20, center + 21, 5)

    def crosses_highlight(frame):
        # A lighter column through the whole highlight, with the saturated tint on both sides.
        def red(x, y):
            return frame[(y * WIDTH + x) * 3]

        for x in range(WIDTH // 4, CONTENT_RIGHT - 3):
            if all(red(x - 3, y) < 60 and red(x + 3, y) < 60 and red(x, y) - red(x - 3, y) >= 30
                   for y in highlight_lines):
                return x
        return None

    lines = range(4, HEIGHT - 4, 6)

    def hairlines(frame, columns):
        found = []
        for x in columns:
            hits = 0
            for y in lines:
                index = (y * WIDTH + x) * 3
                value = frame[index]
                if frame[index - 9] - value >= 12 and frame[index + 9] - value >= 12:
                    hits += 1
            if hits >= len(lines) * 0.7:
                found.append(x)
        return found

    # The line crosses the list in a few frames, so keep every frame of a 60 fps recording.
    fps = 60
    recording = list(frames(path, fps))
    if not recording:
        raise ValueError("The recording has no frames.")
    settled = hairlines(recording[-1], range(WIDTH // 4, CONTENT_RIGHT - 3))
    if not settled:
        raise ValueError("Keep the settled split view with its divider at the end of the recording.")
    limit = settled[0] - 4
    errors = []
    for index, frame in enumerate(recording):
        stray = hairlines(frame, range(3, limit))
        if stray:
            errors.append(f"{index / fps:.2f}s: a divider is drawn at x={stray[0]}, left of the list edge at x={settled[0]}")
        elif (inside := crosses_highlight(frame)) is not None:
            errors.append(f"{index / fps:.2f}s: the divider at x={inside} crosses the selected row")
    if errors:
        raise ValueError("\n".join(errors))
    print(f"Divider entry passed (divider settles at x={settled[0]}, none left of it in {len(recording)} frames).")


def verify_deselection(path):
    visible = []
    cleared_frames = 0
    reappearance = None
    title_offsets = []
    for index, frame in enumerate(frames(path)):
        if index == 0:
            original_title = ink_bounds(frame, WIDTH * 2 // 5, CONTENT_RIGHT, 31, 47, 125)
            if not original_title:
                raise ValueError("Start with the detail title visible in the settled split view.")
            original_frame = frame

        # The list title stays to the left of the original detail title.
        title = ink_bounds(frame, original_title[0] - 3, CONTENT_RIGHT, 31, 47, 125)
        if title and title[1] < CONTENT_RIGHT - 5:
            message = ink_bounds(frame, title[0] - 8, CONTENT_RIGHT, 85, 103, 125)
            if message:
                title_offsets.append((index, title[0], message[0] - title[0]))
        # Use the initial frame to mask the clock glyphs. Track the title's
        # lower strokes above the status icon while it passes behind the clock.
        trailing_ink = []
        for y in range(38, 46):
            for x in range(CONTENT_RIGHT, WIDTH):
                pixel = (y * WIDTH + x) * 3
                if frame[pixel] < 125 and original_frame[pixel] > 195:
                    trailing_ink.append(x)
        title_x = title[0] if title else min(trailing_ink, default=None)
        if title_x is not None:
            if cleared_frames >= 2 and reappearance is None:
                reappearance = index
            visible.append((index, title_x))
            cleared_frames = 0
        elif visible:
            cleared_frames += 1

    if reappearance is not None:
        raise ValueError(f"{reappearance / FPS:.2f}s: detail title reappears after clearing")
    if not visible or cleared_frames < FPS // 2:
        raise ValueError("Record from the settled selection through at least half a second after deselection.")

    distinct_positions = {x for _, x in visible}
    if len(distinct_positions) < 4:
        raise ValueError("Too few title positions. Record with Slow Animations enabled.")
    for (_, previous), (index, x) in zip(visible, visible[1:]):
        if previous < CONTENT_RIGHT - 3 and x < previous - 3:
            raise ValueError(f"{index / FPS:.2f}s: detail title moves back to the left")

    if not title_offsets or len({x for _, x, _ in title_offsets}) < 4:
        raise ValueError("Record the first message alongside the outgoing title")
    _, _, initial_gap = title_offsets[0]
    for index, _, gap in title_offsets:
        if abs(gap - initial_gap) > 5:
            raise ValueError(f"{index / FPS:.2f}s: detail title drifts relative to the outgoing pane")

    last_index, last_x = visible[-1]
    if last_x < WIDTH - 10:
        raise ValueError(f"{last_index / FPS:.2f}s: detail title disappears before reaching the screen edge")
    print(f"Deselection slide passed. Last visible title frame: {last_index / FPS:.2f}s.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video", help="MP4 recording from before the tap through the settled state")
    parser.add_argument("--deselection", action="store_true", help="check the outgoing detail title")
    parser.add_argument("--select-button", action="store_true", help="check Select during tiled sidebar opening")
    parser.add_argument("--sidebar-entry", action="store_true",
                        help="check that bubbles are not drawn twice when opening with the tiled sidebar visible")
    parser.add_argument("--divider-entry", action="store_true",
                        help="check that the divider does not cross the list on the first open after launch")
    parser.add_argument("--settle", action="store_true",
                        help="check that the title settles without overshoot when opening from the full-width list")
    parser.add_argument("--row", type=int, choices=range(1, 11), metavar="1–10",
                        help="selected row to track in the opening recording")
    parser.add_argument("--interrupted", action="store_true", help="require the tiled sidebar to reverse in flight")
    parser.add_argument("--reversal", action="store_true",
                        help="check Select and the incoming title when a tap reverses the opening tiled sidebar")
    args = parser.parse_args()
    try:
        if args.select_button:
            verify_select_button(args.video)
        elif args.reversal:
            verify_reversal(args.video)
        elif args.settle:
            verify_title_settle(args.video)
        elif args.sidebar_entry:
            verify_sidebar_entry(args.video)
        elif args.divider_entry:
            verify_divider_entry(args.video, args.row)
        elif args.deselection:
            verify_deselection(args.video)
        else:
            verify(args.video, args.row, interrupted=args.interrupted)
    except ValueError as error:
        raise SystemExit(str(error)) from error
