#!/usr/bin/env python3
"""Check SidebarChatApp source rules and optionally exercise the simulator."""
import argparse
import json
from pathlib import Path
import re
import signal
from statistics import median
import struct
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
CONVERSATION_NAMES = (
    "Alex Morgan", "Jamie Chen", "Sam Rivera", "Jordan Park",
    "Avery Brooks", "Taylor Reed", "Casey Patel", "Riley Kim",
    "Morgan Shaw", "Cameron Lee", "Drew Foster", "Quinn Davis",
    "Reese Howard", "Rowan Bell", "Parker Scott", "Blair Nguyen",
    "Sage Allen", "Ellis Young", "Kendall Ross", "Skyler Hall",
    "Emery Ward", "Logan Hughes", "Finley Clark", "Hayden Cole",
    "Dylan Lewis", "Jules Diaz", "Robin Lane", "Milan Shah",
    "Arden Stone", "Wren Baker", "Ari Nair", "Remy Price",
    "Sidney Wood", "Toby Hill", "Shiloh Gray", "Noel Cruz",
    "Devon Owen", "Marley King", "Frankie Wells", "Harper Fox",
)

def conversation_name(number):
    return CONVERSATION_NAMES[number - 1]

CHAT = conversation_name(1)
RECENT_INCOMING = "Will do. See you Saturday!"
LATEST_MESSAGE = "See you at two!"
# Conversation titles are glass capsule buttons that open the contact. Other titles are headings.
TITLE_ROLES = ("Heading", "Button")
CONTACT_PHONE = "+1 (555) 0138"


def center_y(frame):
    return frame["y"] + frame["height"] / 2


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def source_rules(root):
    rules = {
        r"\.(?:leftBarButtonItems?|rightBarButtonItems?|toolbarItems|tabs|viewControllers|isToolbarHidden|isNavigationBarHidden|contentOffset(?:\.[xy])?)\s*=(?!=)": (
            "Use UIKit's explicit setter with an animation argument where available."
        ),
        r"\bperformWithoutAnimation\b": "Keep Simulator Slow Animations effective.",
        r"\bUIPlatformGlassInteractionView\b": "Use the UIKitCorePrivate sidebar button accessor.",
        r"\b(?:snapshotView|drawHierarchy)\b": "Animate the live conversation panes.",
    }
    chat_rules = {
        r"\bpreferredTransition\b|\.zoom\b": "Use the standard navigation transition in Chat, without zoom.",
    }
    sources = sorted((root / "SidebarChatApp").rglob("*.swift"))
    require(sources, f"No app sources found in {root}")
    failures = []
    for path in sources:
        file_rules = rules if path.name.startswith("Home") else rules | chat_rules
        if path.name != "ChatMessageMenuPreview.swift":
            file_rules = file_rules | {r"\bresizableSnapshotView\b": "Animate the live conversation panes."}
        for number, line in enumerate(path.read_text().splitlines(), 1):
            for pattern, message in file_rules.items():
                if re.search(pattern, line):
                    failures.append(f"{path}:{number}: {message}")
    for name in ("HomeViewController.swift", "ChatListViewController.swift", "ContactDetailViewController.swift"):
        path = root / "SidebarChatApp" / name
        if not re.search(r"\btopEdgeEffect\.style\s*=\s*\.soft\b", path.read_text()):
            failures.append(f"{path}: Use the native soft top scroll edge effect.")
    require(not failures, "\n".join(failures))


def screenshot_pixels(path):
    width, height = 950, 668
    pixels = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(path), "-vf", f"scale={width}:{height},format=gray",
        "-frames:v", "1", "-f", "rawvideo", "pipe:1",
    ], timeout=15)
    require(len(pixels) == width * height, "Expected one screenshot frame")
    return width, pixels


def verify_conversation_divider_screenshot(path):
    """Check the full-height divider on the unfolded landscape Duo, without contacts."""
    width, pixels = screenshot_pixels(path)
    edge = round(width * 0.42)
    verify_conversation_divider_pixels(width, pixels, edge, label=path)


def verify_conversation_divider_pixels(width, pixels, edge, *, label="frame"):
    height = len(pixels) // width
    coverage = []
    for x in range(edge - 2, edge + 3):
        visible = 0
        for y in range(8, height - 8):
            value = pixels[y * width + x]
            # Leave room for the list's scrollbar beside the divider.
            left = value - pixels[y * width + x - 10]
            right = value - pixels[y * width + x + 10]
            if (left >= 8 and right >= 8) or (left <= -8 and right <= -8):
                visible += 1
        coverage.append(visible / (height - 16))
    require(max(coverage) >= 0.95,
            f"Expected a continuous conversation divider near {edge} pt: {label}")


def divider_handle_coverage(width, pixels, edge):
    """Return the share of rows around the vertical center that show a grip at least 4 pt wide."""
    height = len(pixels) // width
    center = height // 2
    rows = range(center - 15, center + 16)
    covered = 0
    for y in rows:
        run = longest = 0
        for x in range(edge - 6, edge + 7):
            value = pixels[y * width + x]
            # Compare with the backgrounds past either side of the 6 pt grip.
            left = value - pixels[y * width + edge - 12]
            right = value - pixels[y * width + edge + 12]
            run = run + 1 if abs(left) >= 8 and abs(right) >= 8 else 0
            longest = max(longest, run)
        covered += longest >= 4
    return covered / len(rows)


def verify_divider_handle_pixels(width, pixels, edge, *, shown, label="frame"):
    coverage = divider_handle_coverage(width, pixels, edge)
    if shown:
        require(coverage >= 0.9, f"Expected the divider grip centered on the divider near {edge} pt: {label}")
        center = len(pixels) // width // 2
        contrast = median(
            abs(pixels[row * width + edge + offset] - pixels[row * width + edge + background])
            for row in range(center - 15, center + 16)
            for background, offsets in [(-12, range(-3, 0)), (12, range(3))]
            for offset in offsets
        )
        require(47 <= contrast <= 55, f"Expected a translucent divider grip, got contrast {contrast}: {label}")
    else:
        require(coverage <= 0.5, f"Expected no divider grip near {edge} pt: {label}")


# Messages draws the contact card on a blue-tinted charcoal in dark appearance, with rows one step lighter.
CONTACT_COLORS = {
    "dark": ((24, 28, 31), (51, 57, 64)),
    "light": ((242, 242, 247), (255, 255, 255)),
}


def verify_contact_colors(screenshot, outline):
    data = json.loads(Path(outline).read_text())["data"]
    width, height = round(data["screen"]["width"]), round(data["screen"]["height"])
    pixels = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(screenshot), "-vf", f"scale={width}:{height},format=rgb24",
        "-frames:v", "1", "-f", "rawvideo", "pipe:1",
    ], timeout=15)
    row = next(item["frame"] for item in data["entries"]
               if item.get("label", "").startswith("mobile, "))
    middle = round(row["y"] + row["height"] / 2)

    def color(x, y):
        index = (y * width + x) * 3
        return tuple(pixels[index:index + 3])

    background, cell = color(round(row["x"]) - 8, middle), color(round(row["x"]) + 6, middle)
    require(any(all(abs(a - b) <= 4 for a, b in zip(background, expected[0]))
                and all(abs(a - b) <= 4 for a, b in zip(cell, expected[1]))
                for expected in CONTACT_COLORS.values()),
            f"Match the Messages contact card colors in {screenshot.name}, got background {background} and row {cell}")


def verify_chat_separator_screenshot(path, row, trailing_inset, leading_inset=102):
    width, pixels = screenshot_pixels(path)
    edge = round(row["x"] + row["width"])
    expected_start = row["x"] + leading_inset
    expected_end = edge - trailing_inset
    lines = []
    for y in range(round(row["y"] + row["height"]) - 4, round(row["y"] + row["height"]) + 2):
        dark = [x for x in range(round(row["x"]), min(edge, width))
                if pixels[(y - 2) * width + x] - pixels[y * width + x] >= 8]
        if dark:
            lines.append(dark)
    require(lines, "Expected a visible separator below the conversation row")
    line = max(lines, key=len)
    require(abs(line[0] - expected_start) <= 2 and abs(line[-1] - expected_end) <= 2,
            f"Expected separator endpoints near ({expected_start}, {expected_end}), got ({line[0]}, {line[-1]})")


def verify_no_top_chat_separator(path, row):
    width, pixels = screenshot_pixels(path)
    # Sample inside the split list's text inset and the tightest trailing inset.
    left = round(row["x"]) + 104
    right = min(width, round(row["x"] + row["width"]) - 38)
    require(right > left, "Expected a visible first conversation row")
    top = round(row["y"])
    for y in range(top - 3, top + 3):
        dark = sum(min(pixels[(y - 2) * width + x], pixels[(y + 2) * width + x])
                   - pixels[y * width + x] >= 5 for x in range(left, right))
        require(dark < (right - left) * 0.8, f"Unexpected separator above the first conversation in {path.name}")


def verify_full_width_row_margins(path, row, screen, *, editing=False, trailing_inset=20):
    width, height = round(screen["width"]), round(screen["height"])
    pixels = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(path), "-vf", f"scale={width}:{height},format=rgb24",
        "-frames:v", "1", "-f", "rawvideo", "pipe:1",
    ], timeout=15)
    avatar = []
    left, right = round(row["x"]), round(row["x"] + row["width"])
    for y in range(round(row["y"] + 14), min(height, round(row["y"] + 59))):
        for x in range(left, min(right, left + 140)):
            index = (y * width + x) * 3
            red, green, blue = pixels[index:index + 3]
            if green - red > 35 and blue - red > 35 and abs(blue - green) < 25:
                avatar.append(x)
    require(avatar, "Expected the conversation avatar in the row")
    leading = 58 if editing else 26
    require(abs(min(avatar) - left - leading) <= 1,
            f"Expected the avatar {leading} pt from the row edge, got {min(avatar) - left} pt")
    lines = []
    for y in range(round(row["y"] + row["height"]) - 3, min(height, round(row["y"] + row["height"]) + 2)):
        dark = []
        for x in range(left, right):
            index = (y * width + x) * 3
            above = index - 2 * width * 3
            if sum(pixels[above:above + 3]) - sum(pixels[index:index + 3]) >= 24:
                dark.append(x)
        if dark:
            lines.append(dark)
    require(lines, "Expected a native separator below the row")
    line = max(lines, key=len)
    text_leading = leading + 44 + 12
    require(abs(line[0] - left - text_leading) <= 2,
            f"Expected the text and separator to start {text_leading} pt from the row edge, got {line[0] - left} pt")
    require(abs(line[-1] - (right - trailing_inset)) <= 2,
            f"Expected {trailing_inset} pt after the separator, got {right - line[-1]} pt")


def verify_soft_edge_screenshot(path, home=False):
    # Compare local contrast at the title's height to detect a fully hidden row label.
    width, pixels = screenshot_pixels(path)
    if home:
        # The Home title ends above this strip. Row text stays visible there through the soft edge.
        strip = [pixel for y in range(56, 67) for pixel in pixels[y * width + 299:y * width + 348]]
        require(max(strip) - min(strip) >= 16, "Home row text is missing behind the navigation bar")
        print("Home row text is visible behind the navigation bar.")
        return

    contrast = max(
        max(pixels[y * width + 165:y * width + 177])
        - min(pixels[y * width + 149:y * width + 162])
        for y in range(48, 67)
    )
    require(contrast >= 16, "Chat 1 text is missing behind the navigation title")
    print("Chat 1 text is visible behind the navigation title.")


def verify_bubble_toolbar_gap(path):
    width, pixels = screenshot_pixels(path)
    # The first outgoing bubble crosses y=163 and the button is widest at y=148.
    bubble = [x for x in range(760, 870) if pixels[163 * width + x] < 242]
    button = [x for x in range(872, 891) if pixels[148 * width + x] < 245]
    require(bubble and button, f"Expected the outgoing bubble and vertical toolbar in {path}")
    gap = min(button) - max(bubble)
    require(10 <= gap <= 14, f"Expected a gap of about 12 pt, found {gap} in {path}")
    print(f"Outgoing bubble to toolbar gap: {gap} pt ({path.name}).")


def verify_detail_rotation_video(path):
    width, height = 120, 170
    pixels = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(path),
        "-vf", f"fps=60,scale={width}:{height},format=rgb24",
        "-f", "rawvideo", "pipe:1",
    ], timeout=30)
    frame_bytes = width * height * 3
    require(len(pixels) >= frame_bytes * 60, "Record both rotations with the conversation open")
    for index, offset in enumerate(range(0, len(pixels), frame_bytes)):
        frame = pixels[offset:offset + frame_bytes]
        blue = sum(b - r > 60 and b - g > 20 and g > 80
                   for r, g, b in zip(frame[::3], frame[1::3], frame[2::3]))
        require(blue >= width * height // 100,
                f"Outgoing bubbles disappear near {index / 60:.2f}s during detail rotation")


def verify_detail_soft_edge_video(path):
    from verify_selection_video import WIDTH, frames

    def visible_bubble_pixels(frame):
        # Sample the outgoing blue bubble at title height, to the right of the title.
        return sum(
            frame[pixel + 2] - frame[pixel] > 10 and frame[pixel + 1] - frame[pixel] > 5
            for y in range(30, 55)
            for pixel in range((y * WIDTH + 470) * 3, (y * WIDTH + 680) * 3, 3)
        )

    counts = [visible_bubble_pixels(frame) for frame in frames(path)]
    require(counts and counts[0] < 150, "Start with the conversation at its top")
    require(sum(count >= 150 for count in counts) >= 3,
            "No message bubble was visible behind the detail navigation bar")
    print("Outgoing message bubble is visible behind the detail navigation bar.")


class Journey:
    def __init__(self, device, output, settle):
        self.device = device
        self.output = output
        self.settle = settle
        output.mkdir(parents=True, exist_ok=True)

    def command(self, *args):
        return ["sim-use", *args, "--device", self.device]

    def run(self, *args):
        return subprocess.check_output(self.command(*args), text=True, timeout=45)

    def wait(self, name, predicate):
        last_error = ""
        for _ in range(12):
            raw = self.run("describe-ui", "--json", "--no-raw")
            (self.output / f"{name}.json").write_text(raw)
            try:
                data = json.loads(raw)["data"]
                self.screen = data["screen"]
                bundle_id = data["appPackage"]
                require(bundle_id == "com.example.SidebarChatApp"
                        or (not bundle_id and data.get("appLabel") == "SidebarChatApp"),
                        "Open SidebarChatApp.")
                return predicate(data["entries"])
            except RuntimeError as error:
                last_error = str(error)
                time.sleep(0.3)
        raise RuntimeError(f"{name}: {last_error}. See {self.output}")

    @staticmethod
    def element(entries, label, role=None):
        roles = (role,) if isinstance(role, str) else role
        matches = [item for item in entries if item.get("label") == label
                   and (roles is None or item["role"] in roles)]
        require(len(matches) == 1, f"Expected one {role or 'element'} labelled {label}, got {len(matches)}")
        return matches[0]["frame"]

    def tap(self, frame):
        self.run("tap", "--point", f"{frame['x'] + frame['width']/2},{frame['y'] + frame['height']/2}")
        time.sleep(self.settle)

    def list_only(self, entries, sidebar):
        self.element(entries, "Conversations", "Heading")
        self.element(entries, "Hide Sidebar" if sidebar else "Toggle sidebar", "Button")
        require(sum(item.get("label") in ("Hide Sidebar", "Toggle sidebar")
                    for item in entries) == 1, "Exactly one sidebar button must be visible")
        require(not any(item.get("label") in (RECENT_INCOMING, "Expand Conversation", "Show Conversations")
                        or (item.get("label") == CHAT and item["role"] in TITLE_ROLES)
                        for item in entries), "Selection must be cleared")
        return self.element(entries, CHAT, "StaticText")

    def latest_message_above_composer(self, entries):
        latest = self.element(entries, LATEST_MESSAGE, "StaticText")
        previous = self.element(entries, RECENT_INCOMING, "StaticText")
        composer = self.element(entries, "Message", "TextArea")
        require(previous["y"] + previous["height"] <= latest["y"],
                "Keep messages in chronological order on screen")
        require(latest["y"] + latest["height"] <= composer["y"],
                "A newly opened conversation must show its latest message above the composer")

    def detail(self, entries, expanded=False):
        title = self.element(entries, CHAT, TITLE_ROLES)
        message = self.element(entries, RECENT_INCOMING, "StaticText")
        button = self.element(entries, "Show Conversations" if expanded else "Expand Conversation", "Button")
        reply = self.element(entries, LATEST_MESSAGE, "StaticText")
        require(message["x"] < reply["x"] and reply["x"] + reply["width"] < button["x"],
                "Align incoming and outgoing messages on opposite sides before the toolbar")
        require(not any(item["role"] == "Button" and item.get("label") == "Close"
                        for item in entries), "The right toolbar must omit the close button")
        if expanded:
            require(0 <= title["x"] <= 32, "Keep the expanded detail title inside the leading edge")
            require(title["x"] <= message["x"] <= title["x"] + 36,
                    "Keep the first message near the leading edge of expanded detail")
            require(not any(item.get("label") in ("Conversations", "Toggle sidebar", "Hide Sidebar")
                            for item in entries), "The list header and sidebar button must slide away")
        else:
            header = self.element(entries, "Conversations", "Heading")
            row = self.element(entries, CHAT, "StaticText")
            edge = row["x"] + row["width"]
            require(abs(center_y(header) - center_y(title)) <= 2, "Align both navigation titles vertically")
            require(edge <= title["x"] <= edge + 32, "Align the detail title to the pane's leading edge")
            require(message["x"] >= edge and message["x"] + message["width"] <= button["x"],
                    "The message must fit in the detail pane")
        return button

    def verify_checkmark_drag(self):
        self.tap(self.wait("select-conversations", lambda entries: self.element(entries, "Select", "Button")))
        trash = "Delete Selected Conversations"

        def visible_rows(entries):
            rows = [item["frame"] for item in entries if item["role"] == "StaticText"
                    and item.get("label") in CONVERSATION_NAMES]
            require(len(rows) >= 4, "Expected at least four visible conversations")
            return sorted(rows, key=lambda row: row["y"])

        rows = self.wait("rows-before-checkmark-drag", visible_rows)
        x = rows[0]["x"] + 40
        start = rows[0]["y"] + rows[0]["height"] / 2
        end = rows[3]["y"] + rows[3]["height"] / 2

        def verify_count(entries, count):
            require(not any(item.get("label") in ("Search", "Search Conversations")
                            and item["role"] in ("TextField", "Button") for item in entries),
                    "Replace toolbar search with the trash action during selection")
            item = next((item for item in entries if item.get("label") == trash), {})
            require(item.get("value") == f"{count} conversations selected",
                    f"Expected {count} checked conversations after dragging")
            require(item.get("region", {}).get("label") == "Toolbar",
                    "Keep the trash action in the list's bottom toolbar")
            require(visible_rows(entries)[:4] == rows[:4], "Dragging across checkmarks must leave rows in place")

        self.run("swipe", f"{x},{start}", f"{x},{end}", "--duration", "0.8")
        self.wait("checked-by-drag", lambda entries: verify_count(entries, 4))
        screenshot = self.output / "checked-by-drag.png"
        self.run("screenshot", "--output", str(screenshot))
        width, pixels = screenshot_pixels(screenshot)
        white_columns = [
            column for column in range(round(x) - 18, round(x) + 19)
            if any(pixels[line * width + column] > 235 for line in range(round(start) - 2, round(start) + 3))
        ]
        require(white_columns and abs((min(white_columns) + max(white_columns)) / 2 - x) <= 1,
                "Center the selected checkmark 40 pt from the row's leading edge")
        background_edge = next((column for column in range(round(rows[0]["x"]), min(white_columns))
                                if pixels[round(start) * width + column] < 170), None)
        require(background_edge is not None and 11 <= min(white_columns) - background_edge <= 12,
                "Leave approximately 11 pt between the selection background edge and the checkmark")
        self.run("swipe", f"{x},{end}", f"{x},{start}", "--duration", "0.8")
        self.wait("unchecked-by-drag", lambda entries: verify_count(entries, 0))

    def verify_two_finger_selection(self):
        first = self.wait("first-row", lambda entries: self.element(entries, conversation_name(1), "StaticText"))
        second = self.wait("second-row", lambda entries: self.element(entries, conversation_name(2), "StaticText"))
        third = self.wait("third-row", lambda entries: self.element(entries, conversation_name(3), "StaticText"))
        last = self.wait("fourth-row", lambda entries: self.element(entries, conversation_name(4), "StaticText"))
        x = first["x"] + 100
        start = first["y"] + first["height"] / 2
        end = last["y"] + last["height"] / 2
        self.run("ios", "multi-touch",
                 "--x1", str(x), "--y1", str(start), "--x2", str(x + 35), "--y2", str(start),
                 "--x1-end", str(x), "--y1-end", str(end), "--x2-end", str(x + 35), "--y2-end", str(end),
                 "--duration", "0.8", "--steps", "20")

        def checked(entries, count):
            self.element(entries, "Done", "Button")
            trash = next((item for item in entries if item.get("label") == "Delete Selected Conversations"), {})
            require(trash.get("value") == f"{count} conversations selected",
                    f"Expected {count} conversations to be checked")
            return self.element(entries, "Done", "Button")

        def verify_join(name, joined):
            screenshot = self.output / f"{name}.png"
            self.run("screenshot", "--output", str(screenshot))
            pixels = subprocess.check_output([
                "ffmpeg", "-v", "error", "-i", str(screenshot),
                "-vf", "scale=950:668,format=rgb24",
                "-frames:v", "1", "-f", "rawvideo", "pipe:1",
            ], timeout=15)

            def tinted(x, y):
                offset = (round(y) * 950 + round(x)) * 3
                red, green, blue = pixels[offset:offset + 3]
                return blue - red > 75 and blue - green > 30

            edge = second["x"] + 23
            center = second["x"] + second["width"] / 2
            for y in (second["y"] + 2, third["y"] - 3, third["y"] + 2):
                require(tinted(edge, y) == joined, "Join only neighbouring checked rows")
            require(tinted(center, third["y"] + 2), "Keep the third row checked")
            require(not tinted(edge, first["y"] + 2), "Round the outside of the first selected group")

        self.wait("gesture-selected-four", lambda entries: checked(entries, 4))
        verify_join("adjacent-selection", joined=True)
        self.tap(second)
        done = self.wait("tap-unchecked-one", lambda entries: checked(entries, 3))
        verify_join("separated-selection", joined=False)
        self.tap(done)
        self.wait("selection-mode-dismissed", lambda entries: self.element(entries, "Select", "Button"))
        self.tap(first)
        self.wait("conversation-opened", lambda entries: self.element(entries, conversation_name(1), TITLE_ROLES))

    def verify_conversation_deletion(self):
        trash = "Delete Selected Conversations"
        first, second = conversation_name(5), conversation_name(6)
        self.tap(self.wait("select-conversations", lambda entries: self.element(entries, "Select", "Button")))
        for title in (first, second):
            self.tap(self.wait(f"check-{title}", lambda entries: self.element(entries, title, "StaticText")))

        def checked(entries):
            self.element(entries, "2 Conversations Selected", "StaticText")
            require(not any(item.get("label") == "Message" for item in entries),
                    "Replace the conversation and composer with the selection count")
            item = next((item for item in entries if item.get("label") == trash), {})
            require(item.get("value") == "2 conversations selected", "Keep both conversations checked")
            button = self.element(entries, trash, "Button")
            row = self.element(entries, first, "StaticText")
            require(button["x"] + button["width"] <= row["x"] + row["width"] + 2,
                    "Keep the bottom toolbar within the conversation list")
            require(self.screen["height"] - 90 <= button["y"] < self.screen["height"],
                    "Place the trash action near the bottom edge")
            return button

        anchor = self.wait("trash-ready", checked)
        self.run("screenshot", "--output", str(self.output / "selection-toolbar.png"))
        self.tap(anchor)

        def confirmation(entries):
            title = self.element(entries, "Delete 2 Conversations?", "StaticText")
            button = self.element(entries, "Delete", "Button")
            require(title["y"] < button["y"] < anchor["y"],
                    "Place the confirmation above the trash button")
            require(abs(button["x"] + button["width"] / 2 - anchor["x"] - anchor["width"] / 2) <= 2,
                    "Anchor the confirmation horizontally to the trash button")
            return button

        self.wait("anchored-deletion-confirmation", confirmation)
        self.run("screenshot", "--output", str(self.output / "delete-confirmation.png"))
        time.sleep(self.settle)
        self.run("tap", "--point", "650,300")
        time.sleep(self.settle)
        self.tap(self.wait("trash-after-cancel", checked))
        self.tap(self.wait("confirm-deletion", confirmation))

        def deleted(entries):
            require(not any(item.get("label") in (first, second) for item in entries),
                    "Remove both checked conversations and close the deleted detail")
            self.element(entries, conversation_name(4), "StaticText")
            self.element(entries, conversation_name(7), "StaticText")
            self.element(entries, "Select", "Button")
            self.conversation_search_field(entries)

        self.wait("deleted-conversations", deleted)
        self.run("ios", "rotate", "portrait")
        self.wait("deleted-in-portrait", deleted)
        subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process",
                        self.device, "com.example.SidebarChatApp"], check=True, timeout=15)
        def chat_tab(entries):
            for label in ("Chat", "Toggle sidebar"):
                if any(item.get("label") == label for item in entries):
                    return label, self.element(entries, label)
            raise RuntimeError("Expected Chat or its sidebar control")

        label, frame = self.wait("relaunch-chat-tab", chat_tab)
        self.tap(frame)
        if label != "Chat":
            self.tap(self.wait("relaunch-chat-sidebar", lambda entries: self.element(entries, "Chat", "StaticText")))
        def restored(entries):
            self.element(entries, first, "StaticText")
            self.element(entries, second, "StaticText")

        self.wait("conversations-restored-after-relaunch", restored)

    def verify_folded_detail(self):
        expand = "Expand Conversation"
        restore = "Show Conversations"

        def folded(entries, expanded):
            title = self.element(entries, conversation_name(5), TITLE_ROLES)
            composer = self.element(entries, "Message", "TextArea")
            button = self.element(entries, restore if expanded else expand, "Button")
            if expanded:
                require(not any(item.get("label") in ("Conversations", conversation_name(7)) for item in entries),
                        "Folding an expanded conversation must keep the list hidden")
                require(0 <= title["x"] <= composer["x"] <= 60,
                        "The expanded detail title and composer must start inside the display")
            else:
                row = self.element(entries, conversation_name(7), "StaticText")
                hinge = 951 / 2
                require(abs(row["x"] + row["width"] - hinge) <= 2,
                        "The folded list must end at the center hinge")
                require(hinge <= title["x"] <= composer["x"],
                        "The detail title and composer belong on the right of the hinge")
            require(composer["x"] + composer["width"] <= button["x"],
                    "The folded composer must stay inside the detail pane")
            return button

        self.run("swipe", "660,260", "660,470", "--duration", "0.55")
        time.sleep(self.settle)
        anchor_label = "They make their own iced tea, too."

        def anchor_distance(entries):
            message = self.element(entries, anchor_label, "StaticText")
            composer = self.element(entries, "Message", "TextArea")
            return composer["y"] - message["y"]

        initial_distance = self.wait("folded-scroll-anchor-before", anchor_distance)

        def preserve_anchor(entries):
            require(abs(anchor_distance(entries) - initial_distance) <= 24,
                    "Keep the reading position relative to the composer during pane or hinge changes")

        for start_expanded in (False, True):
            self.run("ios", "fold", "open")
            button = self.wait("unfolded-detail", lambda entries: self.element(entries, expand, "Button"))
            if start_expanded:
                self.tap(button)
                self.wait("expanded-before-fold", lambda entries: self.element(entries, restore, "Button"))
                self.wait("expanded-scroll-anchor", preserve_anchor)
            self.run("ios", "fold", "half")
            self.wait(f"folded-scroll-anchor-{start_expanded}", preserve_anchor)
            state = lambda entries: folded(entries, start_expanded)
            self.tap(self.wait(f"folded-{start_expanded}", state))
            self.wait(f"folded-toggle-scroll-anchor-{start_expanded}", preserve_anchor)
            self.tap(self.wait(f"folded-after-tap-{start_expanded}",
                               lambda entries: folded(entries, not start_expanded)))
            self.wait(f"folded-after-restore-{start_expanded}", state)
            self.run("screenshot", "--output", str(self.output / f"folded-{start_expanded}.png"))
        self.run("ios", "fold", "open")
        self.tap(self.wait("expanded-after-unfold", lambda entries: self.element(entries, restore, "Button")))
        self.wait("restored-after-unfold", lambda entries: self.element(entries, "Conversations", "Heading"))
        self.wait("unfolded-scroll-anchor-after", preserve_anchor)

    def verify_sidebar_resume(self):
        def split(entries):
            self.element(entries, conversation_name(6), TITLE_ROLES)
            require(not any(item.get("label") == "Hide Sidebar" for item in entries),
                    "The sidebar must stay closed when returning to the conversation")
            return self.element(entries, conversation_name(7), "StaticText")["width"]

        width = self.wait("before-resume", split)
        self.run("screenshot", "--output", str(self.output / "before-resume.png"))
        for attempt in range(1, 7):
            self.run("ios", "button", "home")
            time.sleep(0.75)
            subprocess.run(["xcrun", "simctl", "launch", self.device, "com.example.SidebarChatApp"],
                           check=True, timeout=15)
            time.sleep(1.2)
            try:
                require(self.wait(f"resume-{attempt}", split) == width,
                        "Returning to the app must preserve the conversation list width")
            finally:
                self.run("screenshot", "--output", str(self.output / f"resume-{attempt}.png"))

    def verify_scrolled_rows(self):
        def visible_rows(entries):
            rows = {item["label"]: item["frame"] for item in entries
                    if item["role"] == "StaticText" and item.get("label") in CONVERSATION_NAMES}
            return dict(sorted(rows.items(), key=lambda row: row[1]["y"]))

        def scrolled(entries):
            rows = visible_rows(entries)
            require(CHAT not in rows and len(rows) >= 5, f"Scroll the list past {CHAT}, got {list(rows)}")
            # Rows under the title or the search bar cannot be tapped.
            whole = [name for name, row in rows.items() if row["y"] >= 100 and row["y"] + row["height"] <= 580]
            require(len(whole) >= 3, f"Expected three whole rows, got {whole}")
            return whole[1]

        def layout(entries, selected):
            rows = [row for name, row in visible_rows(entries).items() if name in names]
            require(len(rows) == len(names), f"Expected rows {names}, got {list(visible_rows(entries))}")
            headings = {item.get("label") for item in entries if item["role"] in TITLE_ROLES}
            require((chat in headings) == selected, "Expected the conversation selection to change")
            require(max(row["height"] for row in rows) - min(row["height"] for row in rows) <= 1,
                    f"Scrolled rows have different heights: {[row['height'] for row in rows]}")
            return rows

        row = self.wait("rows-start", lambda entries: self.element(entries, CHAT, "StaticText"))
        x = row["x"] + row["width"] / 2
        # Start above the search bar in the list's bottom toolbar.
        self.run("swipe", f"{x},520", f"{x},125", "--duration", "0.25")
        time.sleep(max(1, self.settle))
        # The flick keeps decelerating for a while. Wait until two outlines agree.
        previous = None
        for _ in range(12):
            chat = self.wait("rows-scrolled", scrolled)
            rows = visible_rows(json.loads((self.output / "rows-scrolled.json").read_text())["data"]["entries"])
            if previous is not None and previous.keys() == rows.keys() and all(
                    abs(previous[name]["y"] - rows[name]["y"]) <= 0.5 for name in rows):
                break
            previous = rows
            time.sleep(0.5)
        else:
            raise RuntimeError("rows-scrolled: the list did not come to rest")
        names = list(rows)
        index = names.index(chat)
        before = self.wait("rows-scrolled", lambda entries: layout(entries, False))
        self.tap(before[index])
        selected = self.wait("rows-selected", lambda entries: layout(entries, True))
        screenshot = self.output / "rounded-selection.png"
        self.run("screenshot", "--output", str(screenshot))
        width, height = 950, 668
        pixels = subprocess.check_output([
            "ffmpeg", "-v", "error", "-i", str(screenshot),
            "-vf", f"scale={width}:{height},format=rgb24",
            "-frames:v", "1", "-f", "rawvideo", "pipe:1",
        ], timeout=15)
        row = selected[index]
        left = round(row["x"])
        right = round(row["x"] + row["width"])
        top = round(row["y"])
        middle = top + round(row["height"] / 2)

        def tinted(x, y):
            offset = (y * width + x) * 3
            red, green, blue = pixels[offset:offset + 3]
            return blue - red > 75 and blue - green > 30

        require(not tinted(left + 18, middle) and tinted(left + 22, middle)
                and tinted(right - 22, middle) and not tinted(right - 18, middle),
                "Inset the selected background by 20 pt on both sides")
        require(not tinted(left + 22, top + 2) and tinted((left + right) // 2, top + 2),
                "Round the selected background corners without adding a vertical row gap")
        self.tap(selected[index])
        cleared = self.wait("rows-cleared", lambda entries: layout(entries, False))
        for state, rows in (("selected", selected), ("cleared", cleared)):
            require(all(abs(old["y"] - new["y"]) <= 1 for old, new in zip(before, rows)),
                    f"Scrolled rows shifted after the conversation was {state}")

    def verify_overlay_selection(self, expanded=False):
        prefix = "expanded-overlay" if expanded else "overlay"

        def overlay(entries):
            self.detail([item for item in entries if item.get("label") != "Hide Sidebar"], expanded)
            return self.element(entries, "Hide Sidebar", "Button")

        def closed(entries):
            require(not any(item.get("label") == "Hide Sidebar" for item in entries),
                    "The overlay must close")
            if not expanded:
                self.element(entries, "Toggle sidebar", "Button")
            return self.detail(entries, expanded)

        before = self.wait(f"{prefix}-before", closed)
        self.run("swipe", "24,285", "310,285", "--duration", "0.4")
        time.sleep(self.settle)
        self.tap(self.wait(f"{prefix}-open", overlay))
        after = self.wait(f"{prefix}-closed", closed)
        require(before == after, "The detail toolbar moved during the overlay transition")

    def conversation_search_field(self, entries):
        fields = [item for item in entries if item["role"] == "TextField"
                  and item.get("label") != "Message"]
        require(len(fields) == 1, "Show one conversation search field")
        return fields[0]

    def verify_chat_inputs(self):
        message = "50391"
        chat = conversation_name(5)
        other = conversation_name(1)
        def empty_search(entries):
            field = self.conversation_search_field(entries)
            require(field.get("value") in ("Search", "", None)
                    and field.get("label") in ("Search", "Search Conversations"),
                    "The empty search field must display the Search placeholder")
            return field["frame"]

        def hidden_search(entries):
            self.element(entries, "Conversations", "Heading")
            require(not any(item["role"] == "TextField" for item in entries),
                    "With bottom tabs, keep search hidden until the list is pulled down")

        self.wait("portrait-search-hidden", hidden_search)
        self.run("swipe", "180,755", "180,210", "--duration", "0.4")
        self.wait("portrait-search-scrolled-away", hidden_search)
        self.run("swipe", "180,210", "180,805", "--duration", "0.4")
        resting_search = self.wait("search-field", empty_search)
        self.tap(resting_search)
        self.run("type", chat.split()[0])

        def filtered(entries, *, search_at_top):
            row = self.element(entries, chat, "StaticText")
            require(not any(item.get("label") == other for item in entries), "Search must filter unrelated rows")
            field = self.conversation_search_field(entries)["frame"]
            if search_at_top:
                require(not any(item.get("label") in ("Conversations", "Select") for item in entries),
                        "With bottom tabs, focused search replaces the navigation bar")
                require(field["y"] <= resting_search["y"] - 40 and field["y"] + field["height"] <= row["y"],
                        "With bottom tabs, focused search moves up above the list")
            else:
                require(field["y"] >= row["y"] + row["height"], "With the sidebar, search belongs below the list")
            return row

        self.tap(self.wait("search-result", lambda entries: filtered(entries, search_at_top=True)))
        def send_button(entries):
            frame = self.element(entries, "Send", "Button")
            require(frame["width"] == frame["height"] == 44, "Keep the Send hit target at 44 × 44 pt")
            field = self.element(entries, "Message", "TextArea")
            require(frame["x"] >= field["x"] + field["width"], "Keep Send to the right of the composer field")
            require(44 <= field["height"] <= 46, "Use a compact single-line composer at the default text size")
            return frame

        def empty_composer(entries):
            require(not any(item.get("label") == "Send" and item["role"] == "Button" for item in entries),
                    "An empty composer must not show a send button")
            return self.element(entries, "Message", "TextArea")

        self.wait("composer-field", empty_composer)
        self.run("swipe", "330,250", "330,560", "--duration", "0.55")

        def reading_earlier_messages(entries):
            composer = empty_composer(entries)
            require(not any(item.get("label") == LATEST_MESSAGE and item["frame"]["y"] < composer["y"]
                            for item in entries), "Scroll away from the latest message before sending")
            return composer

        self.tap(self.wait("composer-scrolled-field", reading_earlier_messages))
        self.run("type", message)
        ready = self.wait("composer-send", send_button)
        screenshot = self.output / "composer-editing.png"
        self.run("screenshot", "--output", str(screenshot))
        width, height = 669, 951
        pixels = subprocess.check_output([
            "ffmpeg", "-v", "error", "-i", str(screenshot),
            "-vf", f"scale={width}:{height},format=rgb24",
            "-frames:v", "1", "-f", "rawvideo", "pipe:1"
        ], timeout=15)
        blue = []
        # Sample inside the visible capsule, clear of messages behind the glass.
        for y in range(int(ready["y"] + 7), int(ready["y"] + ready["height"] - 7)):
            for x in range(int(ready["x"]), int(ready["x"] + ready["width"])):
                offset = (y * width + x) * 3
                red, green, blue_channel = pixels[offset:offset + 3]
                if blue_channel - red > 80 and blue_channel - green > 30:
                    blue.append((x, y))
        require(blue, "The enabled send button must show a blue background")
        xs, ys = zip(*blue)
        require(max(xs) - min(xs) >= max(ys) - min(ys) + 6,
                "The visible send button must be a horizontal capsule")
        white_arrow = []
        # Sample the center of the capsule, clear of its rounded edges.
        for y in range(min(ys) + 3, max(ys) - 2):
            for x in range(min(xs) + 8, max(xs) - 7):
                offset = (y * width + x) * 3
                if min(pixels[offset:offset + 3]) > 235:
                    white_arrow.append((x, y))
        require(white_arrow, "The enabled send button must show a white arrow")
        arrow_xs, arrow_ys = zip(*white_arrow)
        arrow_width = max(arrow_xs) - min(arrow_xs) + 1
        arrow_height = max(arrow_ys) - min(arrow_ys) + 1
        require(11 <= arrow_width <= 14 and 14 <= arrow_height <= 17,
                f"Expected a roughly 13 × 16 pt send arrow, got {arrow_width} × {arrow_height} pt")
        self.run("ios", "key", "40")
        self.run("type", "Second line")
        message += "\nSecond line"

        def multiline_composer(entries):
            field = self.element(entries, "Message", "TextArea")
            button = self.element(entries, "Send", "Button")
            require(field["height"] > 46, "Return must insert a line and grow the composer")
            require(abs(field["y"] + field["height"] - button["y"] - button["height"]) <= 1,
                    "Keep Send on the composer's bottom row")
            require(any(item["role"] == "TextArea" and item.get("label") == "Message"
                        and item.get("value") == message for item in entries),
                    "Return must leave both lines in the draft")
            return button

        multiline_send = self.wait("composer-multiline", multiline_composer)
        self.run("screenshot", "--output", str(self.output / "composer-multiline.png"))
        self.tap(multiline_send)

        def sent(entries):
            bubble = self.element(entries, message.replace("\n", " "), "StaticText")
            composer = empty_composer(entries)
            require(bubble["height"] > 30, "Render the sent message on two lines")
            require(composer["height"] == 44, "Collapse to one line after sending")
            require(bubble["y"] + bubble["height"] <= composer["y"], "The sent bubble must remain above the composer")

        self.wait("composer-sent", sent)
        self.run("ios", "rotate", "landscape-left")
        time.sleep(self.settle)
        self.wait("landscape-search", lambda entries: filtered(entries, search_at_top=False))
        landscape = json.loads((self.output / "landscape-search.json").read_text())["data"]
        field = self.conversation_search_field(landscape["entries"])["frame"]
        screen = landscape["screen"]
        # sim-use keeps reporting the portrait size after the rotation.
        screen_bottom = screen["y"] + min(screen["width"], screen["height"])
        bottom_gap = screen_bottom - field["y"] - field["height"]
        require(0 <= bottom_gap <= 52, "Keep native search in the bottom toolbar")
        def aligned_composer(entries):
            sent(entries)
            field = self.element(entries, "Message", "TextArea")
            incoming = self.element(entries, RECENT_INCOMING, "StaticText")
            outgoing = self.element(entries, LATEST_MESSAGE, "StaticText")
            require(abs(field["x"] - incoming["x"] - 2) <= 1,
                    "Align the composer and incoming bubble leading edges")
            require(abs(field["x"] + field["width"] + 4 - outgoing["x"] - outgoing["width"] - 14) <= 1,
                    "Align the composer and outgoing bubble trailing edges")

        self.wait("landscape-composer-sent", aligned_composer)
        composer_state = json.loads((self.output / "landscape-composer-sent.json").read_text())["data"]
        composer = self.element(composer_state["entries"], "Message", "TextArea")
        composer_gap = screen_bottom - composer["y"] - composer["height"]
        require(abs(composer_gap - 26.5) <= 1, f"Expected a 28 pt gap below the composer glass, got {composer_gap + 1.5} pt")
        self.run("screenshot", "--output", str(self.output / "landscape-composer.png"))
        require(any(item["role"] == "Group"
                    and item["frame"]["x"] <= composer["x"]
                    and item["frame"]["x"] + item["frame"]["width"] >= composer["x"] + composer["width"]
                    and item["frame"]["y"] < composer["y"]
                    and item["frame"]["y"] + item["frame"]["height"] >= composer["y"] + composer["height"]
                    for item in composer_state["entries"]),
                "The message scroll view must continue behind the composer")

        previous_bubble = self.element(composer_state["entries"], message.replace("\n", " "), "StaticText")
        previous_label = message.replace("\n", " ")
        for number, followup in enumerate(("Newest bubble motion check", "Next bubble motion check"), 1):
            self.tap(self.wait(f"latest-composer-{number}", empty_composer))
            self.run("type", followup)

            def send_ready(entries):
                # Focusing the composer raises the software keyboard, which moves the messages.
                nonlocal previous_bubble
                previous_bubble = self.element(entries, previous_label, "StaticText")
                return self.element(entries, "Send", "Button")

            self.tap(self.wait(f"latest-send-ready-{number}", send_ready))

            def latest_sent(entries):
                bubble = self.element(entries, followup, "StaticText")
                previous = self.element(entries, previous_label, "StaticText")
                field = empty_composer(entries)
                require(sum(item.get("label") == followup and item["role"] == "StaticText" for item in entries) == 1,
                        "Insert each sent bubble exactly once")
                require(bubble["y"] + bubble["height"] < field["y"], "Settle the new bubble above the composer")
                require(abs(previous_bubble["y"] - previous["y"] - bubble["height"] - 26) <= 2,
                        "Move the previous bubble by one new bubble height and the 8 pt spacing")
                require(abs(previous["x"] - previous_bubble["x"]) <= 1,
                        "Keep existing bubble horizontal alignment after sending")
                return bubble

            previous_bubble = self.wait(f"latest-send-settled-{number}", latest_sent)
            previous_label = followup
        self.run("screenshot", "--output", str(self.output / "latest-send-settled.png"))

        if self.run("ios", "keyboard-state").strip() == "soft":
            # The composer's keyboard covers the search field. Drag it away from the messages.
            composer = self.wait("landscape-composer-keyboard", empty_composer)
            x = composer["x"] + composer["width"] / 2
            self.run("swipe", f"{x},{composer['y'] - 120}", f"{x},{screen['height'] - 10}", "--duration", "0.6")
            self.wait("landscape-keyboard-dismissed", self.conversation_search_field)
        self.tap(field)
        self.run("ios", "key-combo", "--modifiers", "227", "--key", "4")
        self.run("ios", "key", "42")
        if self.run("ios", "keyboard-state").strip() == "soft":
            self.tap(self.wait("landscape-close-search", lambda entries: self.element(entries, "close", "Button")))
        else:
            self.run("ios", "key", "40")

        def search_underlap(entries):
            search_field = empty_search(entries)
            center = search_field["y"] + search_field["height"] / 2
            require(any(item.get("label") in CONVERSATION_NAMES
                        and item["role"] == "StaticText"
                        and item["frame"]["y"] <= center < item["frame"]["y"] + item["frame"]["height"]
                        for item in entries),
                    "A conversation row must continue behind the search bar")
            return search_field

        search_field = self.wait("landscape-search-underlap", search_underlap)
        self.run("screenshot", "--output", str(self.output / "landscape-search-underlap.png"))
        start_y = round(search_field["y"] - 30)
        for _ in range(5):
            self.run("swipe", f"180,{start_y}", "180,135", "--duration", "0.4")

        def last_search_row(entries):
            last = self.element(entries, conversation_name(40), "StaticText")
            require(last["y"] + last["height"] <= search_field["y"] + 1,
                    "The last conversation must scroll completely above the search bar")

        self.wait("landscape-search-last-row", last_search_row)

    def verify_chat_search_dismissal(self):
        """From an open landscape conversation, dismiss matching and empty-result searches."""
        def unfiltered(entries):
            field = self.conversation_search_field(entries)
            require(field.get("value") in ("Search", "", None)
                    and field.get("label") in ("Search", "Search Conversations"),
                    "Dismissed search must show its empty placeholder")
            for name in CONVERSATION_NAMES[:4]:
                self.element(entries, name, "StaticText")
            return field["frame"]

        field = self.wait("search-dismissal-start", unfiltered)
        for index, query in enumerate(("Alex", "No matching conversation")):
            self.tap(field)
            self.run("type", query)

            def filtered(entries):
                search = self.conversation_search_field(entries)
                require(query in (search.get("value"), search.get("label")), "Show the active search query")
                require(not any(item.get("label") == "Jamie Chen" for item in entries),
                        "Apply the search before dismissing it")
                if index == 0:
                    self.element(entries, "Alex Morgan", "StaticText")
                else:
                    require(not any(item["role"] == "StaticText" and item.get("label") in CONVERSATION_NAMES
                                    for item in entries), "The unmatched query must return no rows")

            self.wait(f"search-dismissal-filtered-{index}", filtered)
            self.tap(self.wait(f"search-dismissal-close-{index}",
                               lambda entries: self.element(entries, "close", "Button")))
            field = self.wait(f"search-dismissal-restored-{index}", unfiltered)
            self.run("screenshot", "--output", str(self.output / f"search-dismissal-restored-{index}.png"))

        self.tap(field)
        self.run("type", "Jamie")
        self.tap(self.wait("search-result-to-open", lambda entries: self.element(entries, "Jamie Chen", "StaticText")))

        def opened_result(entries):
            self.element(entries, "Jamie Chen", "Button")
            field = self.conversation_search_field(entries)
            require("Jamie" in (field.get("value"), field.get("label")),
                    "Opening a search result must preserve its displayed query")
            require(not any(item.get("label") == "Alex Morgan" for item in entries),
                    "Opening a search result must preserve its filtered list")
            return field["frame"]

        self.tap(self.wait("search-result-query-preserved", opened_result))
        self.tap(self.wait("search-result-close", lambda entries: self.element(entries, "close", "Button")))
        self.wait("search-result-filter-cleared", unfiltered)

    def verify_chat_keyboard_focus(self):
        labels = ("Search Conversations", "Message")
        def fields(entries):
            return {labels[0]: self.conversation_search_field(entries)["frame"],
                    labels[1]: self.element(entries, labels[1], "TextArea")}

        resting = self.wait("keyboard-focus-resting", fields)
        for focused, inactive, name in (("Search Conversations", "Message", "search"),
                                         ("Message", "Search Conversations", "composer")):
            self.tap(resting[focused])
            require(self.run("ios", "keyboard-state").strip() == "soft", "Enable the software keyboard on the Duo")
            def focused_bar(entries):
                active = (self.conversation_search_field(entries)["frame"] if name == "search"
                          else self.element(entries, focused, "TextArea"))
                require(active["y"] < resting[focused]["y"] - 100, "The focused bar must follow the keyboard")
                inactive_role = "TextArea" if inactive == "Message" else "TextField"
                for item in entries:
                    if item["role"] == inactive_role:
                        require(abs(item["frame"]["y"] - resting[inactive]["y"]) <= 1,
                                "The inactive bar must stay at its resting position")

            self.wait(f"keyboard-focus-{name}", focused_bar)
            self.run("screenshot", "--output", str(self.output / f"keyboard-focus-{name}.png"))
            if name == "search":
                self.tap(self.wait("keyboard-focus-close-search", lambda entries:
                                   self.element(entries, "close", "Button")))
                self.wait("keyboard-focus-restored", lambda entries: require(fields(entries) == resting,
                          "Both bars must return to their resting positions after dismissing search"))

    def verify_chat_rotation(self):
        def visible_list(entries):
            self.element(entries, "Conversations", "Heading")
            rows = [
                item for item in entries
                if item["role"] == "StaticText"
                and item.get("label") in CONVERSATION_NAMES
                and 80 <= item["frame"]["y"] <= 600
            ]
            require(len(rows) >= 3, "The conversation list must have visible rows after rotation")

        self.wait("rotation-initial-portrait", visible_list)
        for attempt in range(1, 4):
            self.run("swipe", "--from", "310,760", "--to", "310,230", "--duration", "0.28")
            self.run("ios", "rotate", "landscape-left")
            time.sleep(self.settle)
            self.wait(f"rotation-landscape-{attempt}", visible_list)
            if attempt == 1:
                def sidebar_control(entries):
                    visible = any(item.get("label") == "Hide Sidebar" for item in entries)
                    label = "Hide Sidebar" if visible else "Toggle sidebar"
                    return visible, self.element(entries, label, "Button")

                visible, button = self.wait("rotation-sidebar-control", sidebar_control)
                if not visible:
                    self.tap(button)
                self.wait("rotation-sidebar-open", visible_list)
            self.run("ios", "rotate", "portrait")
            time.sleep(self.settle)
            self.wait(f"rotation-portrait-{attempt}", visible_list)

    def compact_detail(self, entries, title=CHAT):
        self.element(entries, title, TITLE_ROLES)
        self.latest_message_above_composer(entries)
        require(not any(item.get("label") in ("Conversations", "Home", "Chat", "Expand Conversation")
                        for item in entries), "Show only the pushed conversation in compact detail")
        return self.element(entries, "Back")

    def verify_conversation_preview(self):
        name = CHAT
        message = "I will meet you at the station entrance after work and bring the tickets for everyone."

        def row_with_preview(entries, expected):
            row = next((entry for entry in entries if entry.get("label") == name
                        and entry["role"] == "StaticText"), {})
            require(row.get("value") == expected, f"Expected {name}'s latest message in the conversation list")
            return row["frame"]

        initial_row = self.wait("preview-initial", lambda entries: row_with_preview(entries, LATEST_MESSAGE))
        self.tap(initial_row)
        self.tap(self.wait("preview-composer", lambda entries: self.element(entries, "Message", "TextArea")))
        self.run("type", message)
        self.tap(self.wait("preview-send", lambda entries: self.element(entries, "Send", "Button")))
        updated_row = self.wait("preview-after-send", lambda entries: row_with_preview(entries, message))
        require(updated_row["height"] == initial_row["height"], "Keep the row height when a preview wraps")
        self.run("ios", "key", "42")
        self.run("ios", "key", "40")
        self.run("screenshot", "--output", str(self.output / "conversation-previews.png"))
        self.run("ios", "rotate", "portrait")
        self.tap(self.wait("preview-portrait-detail", lambda entries: self.element(entries, "Back", "Button")))
        self.wait("preview-portrait-list", lambda entries: row_with_preview(entries, message))

    def verify_compact_row_margins(self):
        posture = None
        for target, orientation in (("closed", "portrait"), ("closed", "landscape-left"),
                                    ("closed", "landscape-right"), ("open", "portrait")):
            if posture != target:
                self.run("ios", "fold", target)
                posture = target
            tag = f"{target}-{orientation}"
            self.run("ios", "rotate", orientation)
            time.sleep(self.settle)
            row = self.wait(f"margins-{tag}", lambda entries: self.element(entries, CHAT, "StaticText"))
            snapshot = json.loads((self.output / f"margins-{tag}.json").read_text())["data"]
            screen = snapshot["screen"]
            right_bar = any(item.get("label") == "Chat" and item["role"] == "RadioButton"
                            and item["frame"]["x"] > screen["width"] - 90 for item in snapshot["entries"])
            trailing = 0 if right_bar else 20
            screenshot = self.output / f"margins-{tag}.png"
            self.run("screenshot", "--output", str(screenshot))
            verify_full_width_row_margins(screenshot, row, screen, trailing_inset=trailing)
            self.tap(self.wait(f"margins-select-{tag}", lambda entries: self.element(entries, "Select", "Button")))
            done = self.wait(f"margins-done-{tag}", lambda entries: self.element(entries, "Done", "Button"))
            editing = self.wait(f"margins-editing-{tag}", lambda entries: self.element(entries, CHAT, "StaticText"))
            screenshot = self.output / f"margins-editing-{tag}.png"
            self.run("screenshot", "--output", str(screenshot))
            verify_full_width_row_margins(screenshot, editing, screen, editing=True, trailing_inset=trailing)
            self.tap(done)
            self.wait(f"margins-restored-{tag}", lambda entries: self.element(entries, "Select", "Button"))

    def verify_chat_separators(self):
        def first_two_rows(entries):
            return (self.element(entries, CHAT, "StaticText"),
                    self.element(entries, conversation_name(2), "StaticText"))

        def tiled_row(entries):
            self.element(entries, "Hide Sidebar", "Button")
            return first_two_rows(entries)

        first, row = self.wait("tiled-separator-row", tiled_row)
        screenshot = self.output / "tiled-chat-separators.png"
        self.run("screenshot", "--output", str(screenshot))
        verify_no_top_chat_separator(screenshot, first)
        verify_chat_separator_screenshot(screenshot, row, trailing_inset=0)

        self.tap(self.wait("hide-sidebar-for-separator-test", lambda e: self.element(e, "Hide Sidebar", "Button")))

        def list_only_row(entries):
            self.element(entries, "Toggle sidebar", "Button")
            first, row = first_two_rows(entries)
            require(abs(row["x"]) <= 1, "The conversation list must occupy the space left by the sidebar")
            return first, row

        first, row = self.wait("list-only-separator-row", list_only_row)
        screenshot = self.output / "list-only-chat-separators.png"
        self.run("screenshot", "--output", str(screenshot))
        verify_no_top_chat_separator(screenshot, first)
        verify_chat_separator_screenshot(screenshot, row, trailing_inset=0)

        first = self.wait("first-row-before-separator-test", lambda e: self.element(e, CHAT, "StaticText"))
        self.tap(first)

        def split_row(entries):
            self.element(entries, CHAT, TITLE_ROLES)
            return self.element(entries, conversation_name(2), "StaticText")

        row = self.wait("separator-row", split_row)
        screenshot = self.output / "chat-separators.png"
        self.run("screenshot", "--output", str(screenshot))
        verify_chat_separator_screenshot(screenshot, row, trailing_inset=36)

        self.tap(self.wait("select-for-separator-test", lambda entries: self.element(entries, "Select", "Button")))
        done = self.wait("done-for-separator-test", lambda entries: self.element(entries, "Done", "Button"))
        row = self.wait("editing-separator-row", lambda entries: self.element(entries, conversation_name(2), "StaticText"))
        screenshot = self.output / "editing-chat-separators.png"
        self.run("screenshot", "--output", str(screenshot))
        verify_chat_separator_screenshot(screenshot, row, trailing_inset=36, leading_inset=134)

        self.tap(done)
        self.wait("select-restored-for-separator-test", lambda entries: self.element(entries, "Select", "Button"))
        row = self.wait("restored-separator-row", split_row)
        screenshot = self.output / "restored-chat-separators.png"
        self.run("screenshot", "--output", str(screenshot))
        verify_chat_separator_screenshot(screenshot, row, trailing_inset=36)

    def rendered_split_width(self, name, approximate_width):
        screenshot = self.output / f"{name}.png"
        self.run("screenshot", "--output", str(screenshot))
        header = screenshot.read_bytes()[:24]
        require(header[:8] == b"\x89PNG\r\n\x1a\n", "Expected a PNG screenshot")
        width, height = struct.unpack(">II", header[16:24])
        pixels = subprocess.check_output([
            "ffmpeg", "-v", "error", "-i", str(screenshot), "-vf", "format=gray",
            "-frames:v", "1", "-f", "rawvideo", "pipe:1",
        ], timeout=30)
        require(len(pixels) == width * height, "Expected the unscaled screenshot")
        scale = width / self.screen["width"]
        edge = round(approximate_width * scale)
        radius, neighbor = round(3 * scale), round(10 * scale)
        scores = []
        for x in range(edge - radius, edge + radius + 1):
            contrasts = []
            for y in range(round(8 * scale), height - round(8 * scale)):
                value = pixels[y * width + x]
                left = value - pixels[y * width + x - neighbor]
                right = value - pixels[y * width + x + neighbor]
                contrasts.append(min(abs(left), abs(right)) if left * right > 0 else 0)
            coverage = sum(c >= 8 for c in contrasts) / len(contrasts)
            scores.append((coverage, sum(contrasts), -x))
        coverage, _, negative_x = max(scores)
        require(coverage >= 0.95, "Locate the continuous rendered conversation divider")
        return -negative_x / scale

    def verify_split_minimum_width(self):
        chat = conversation_name(5)
        sidebar_row = self.wait("native-sidebar", lambda entries: self.element(entries, "Chat", "StaticText"))
        sidebar_width = self.wait("home-beside-sidebar", lambda entries: self.element(entries, "Item 1", "StaticText"))["x"]
        self.tap(sidebar_row)

        def row(entries):
            return self.element(entries, chat, "StaticText")

        original_row = self.wait("before-width-test", row)
        self.tap(original_row)

        def split_width(entries):
            self.element(entries, chat, TITLE_ROLES)
            return row(entries)["width"]

        original_width = self.wait("split-before-drag", split_width)
        original_rendered_width = self.rendered_split_width("split-width-original", original_width)
        width = original_width
        try:
            if width <= sidebar_width:
                self.run("swipe", f"{width},320", f"{sidebar_width + 120},320", "--duration", "0.9")

                def wider_split(entries):
                    width = split_width(entries)
                    require(width > sidebar_width, "Allow dragging the divider wider than the sidebar")
                    return width

                width = self.wait("split-after-widening", wider_split)
            self.run("swipe", f"{width},320", "65,320", "--duration", "0.9")

            def minimum_width(entries):
                require(abs(split_width(entries) - sidebar_width) <= 1,
                        f"Clamp the conversation list to the native sidebar width ({sidebar_width} pt)")

            self.wait("split-after-drag", minimum_width)
            self.tap(self.wait("minimum-before-close", row))
            self.wait("minimum-closed", lambda entries: self.element(entries, "Chat", "StaticText"))
            closed_row = self.wait("minimum-list-only", row)
            self.tap(closed_row)
            self.wait("minimum-reopened", minimum_width)
            require(abs(closed_row["width"] - original_row["width"]) <= 1,
                    "Fill the original list area after closing a minimum-width conversation")
        finally:
            self.restore_split_width(split_width, original_width, original_rendered_width)

    def restore_split_width(self, split_width, original_width, original_rendered_width):
        """Drag the divider back to its original rendered pixel. UIKit and the app both remember the width."""
        width = self.wait("split-before-width-restoration", split_width)
        rendered_width = self.rendered_split_width("split-width-before-restoration", width)
        correction = 0
        for attempt in range(5):
            if abs(rendered_width - original_rendered_width) < 0.001:
                break
            if abs(rendered_width - original_rendered_width) < 1:
                # Two opposing drags cancel the pan threshold so a subpoint correction can register.
                direction = -1 if rendered_width > self.screen["width"] / 2 - 65 else 1
                start = round(rendered_width) + direction * 20
                end = start + direction * 71
                back = end - direction * 10
                target = start - direction * 10 + original_rendered_width - rendered_width
                self.run("swipe", f"{start},320", f"{end},320", "--duration", "0.8", "--delta", "5")
                time.sleep(self.settle)
                self.run("swipe", f"{back},320", f"{target},320", "--duration", "0.8", "--delta", "5")
            else:
                self.run("swipe", f"{rendered_width},320", f"{original_rendered_width + correction},320", "--duration", "0.9")
            time.sleep(self.settle)
            width = self.wait(f"split-width-restoration-{attempt}", split_width)
            rendered_width = self.rendered_split_width(f"split-width-restoration-{attempt}", width)
            correction += original_rendered_width - rendered_width
        require(abs(rendered_width - original_rendered_width) < 0.001,
                "Restore the divider to its original rendered pixel")

        def restored_width(entries):
            require(abs(split_width(entries) - original_width) <= 1,
                    "Restore the conversation list width after the divider check")

        self.wait("split-width-restored", restored_width)

    def divider_handle_screenshot(self, name, edge, *, shown):
        screenshot = self.output / f"{name}.png"
        self.run("screenshot", "--output", str(screenshot))
        width, pixels = screenshot_pixels(screenshot)
        verify_divider_handle_pixels(width, pixels, round(edge * width / self.screen["width"]),
                                     shown=shown, label=screenshot)

    def verify_divider_handle(self):
        """Start on the unfolded landscape Duo with Home and the tiled sidebar visible, at the default list width."""
        chat = conversation_name(5)
        self.tap(self.wait("handle-sidebar", lambda entries: self.element(entries, "Chat", "StaticText")))
        self.tap(self.wait("handle-list", lambda entries: self.element(entries, chat, "StaticText")))

        def split_width(entries):
            self.element(entries, chat, TITLE_ROLES)
            return self.element(entries, chat, "StaticText")["width"]

        def pane(entries):
            width = split_width(entries)
            composer = self.element(entries, "Message", "TextArea")
            return width, composer["x"] - width

        original_width, composer_gap = self.wait("handle-open", pane)
        # The tiled sidebar and the opening slide must finish before the divider is measured.
        time.sleep(max(self.settle, 1))
        original_rendered_width = self.rendered_split_width("handle-width-original", original_width)
        try:
            self.divider_handle_screenshot("handle-open", original_width, shown=True)
            # Drag the grip itself, at the vertical center of the divider.
            middle = self.screen["height"] / 2
            target = original_width + 70
            self.run("swipe", f"{original_width},{middle}", f"{target},{middle}", "--duration", "0.9")
            time.sleep(self.settle)

            def widened(entries):
                width, gap = pane(entries)
                require(width >= original_width + 40, f"Widen the list by dragging the grip, got {width} pt")
                require(abs(gap - composer_gap) <= 1, "The detail must start at the dragged divider")
                return width

            width = self.wait("handle-widened", widened)
            self.divider_handle_screenshot("handle-widened", width, shown=True)

            row = self.wait("handle-before-close", lambda entries: self.element(entries, chat, "StaticText"))
            self.tap(row)
            self.wait("handle-closed", lambda entries: require(
                not any(item.get("label") == "Expand Conversation" for item in entries), "Close the conversation"))
            self.tap(self.wait("handle-before-reopen", lambda entries: self.element(entries, chat, "StaticText")))

            def reopened(entries):
                require(abs(pane(entries)[0] - width) <= 1, "Keep the dragged list width after reopening")
                require(abs(pane(entries)[1] - composer_gap) <= 1, "The reopened detail must start at the divider")

            self.wait("handle-reopened", reopened)
            time.sleep(self.settle)
            self.divider_handle_screenshot("handle-reopened", width, shown=True)

            self.tap(self.wait("handle-expand", lambda entries: self.element(entries, "Expand Conversation", "Button")))
            self.wait("handle-expanded", lambda entries: self.element(entries, "Show Conversations", "Button"))
            time.sleep(self.settle)
            self.divider_handle_screenshot("handle-expanded", width, shown=False)
            self.tap(self.wait("handle-restore", lambda entries: self.element(entries, "Show Conversations", "Button")))
            self.wait("handle-restored", reopened)
            time.sleep(self.settle)
            self.divider_handle_screenshot("handle-restored", width, shown=True)

            for side, direction in [("list", -1), ("detail", 1)]:
                start = width + direction * 20
                self.run("swipe", f"{start},{middle}", f"{start + direction * 70},{middle}",
                         "--duration", "0.9", "--delta", "5")
                time.sleep(self.settle)
                new_width, gap = self.wait(f"handle-from-{side}", pane)
                require((new_width - width) * direction >= 40, f"Resize from 20 pt inside the {side} pane")
                require(abs(gap - composer_gap) <= 1, "Keep the composer aligned after an off-center drag")
                self.divider_handle_screenshot(f"handle-from-{side}", new_width, shown=True)
                width = new_width
            self.verify_divider_selection(chat, width)
            self.verify_selection_resize(chat)
        finally:
            self.restore_split_width(split_width, original_width, original_rendered_width)

    def verify_divider_selection(self, chat, width):
        """Leave UIKit with a dragged width beyond the limit before replacing the detail."""
        middle = self.screen["height"] / 2
        maximum = self.screen["width"] / 2
        self.run("swipe", f"{width},{middle}", f"{maximum * 1.75},{middle}", "--duration", "0.8", "--delta", "5")
        time.sleep(max(self.settle, 0.8))

        def row_width(entries):
            return self.element(entries, chat, "StaticText")["width"]

        settled = self.wait("handle-maximum", row_width)
        require(abs(settled - maximum) <= 1, "Settle at half the window after dragging past the maximum")
        self.tap(self.wait("handle-select", lambda entries: self.element(entries, "Select", "Button")))
        done = self.wait("handle-done", lambda entries: self.element(entries, "Done", "Button"))
        try:
            selecting = self.wait("handle-selection", row_width)
            self.tap(self.wait("handle-select-row", lambda entries: self.element(entries, chat, "StaticText")))
            self.wait("handle-count", lambda entries: self.element(entries, "1 Conversation Selected", "StaticText"))
            selected = self.wait("handle-selected", row_width)
        finally:
            self.tap(done)
        self.wait("handle-conversation", lambda entries: self.element(entries, chat, TITLE_ROLES))
        restored = self.wait("handle-after-done", row_width)
        for stage, actual in [("Select", selecting), ("selecting a row", selected), ("Done", restored)]:
            require(abs(actual - settled) <= 1, f"Keep the {settled} pt list after {stage}, got {actual} pt")

    def verify_selection_resize(self, chat):
        self.tap(self.wait("resize-select", lambda entries: self.element(entries, "Select", "Button")))
        self.tap(self.wait("resize-check", lambda entries: self.element(entries, chat, "StaticText")))

        def summary(entries):
            width = self.element(entries, chat, "StaticText")["width"]
            label = self.element(entries, "1 Conversation Selected", "StaticText")
            require(abs(label["x"] - width - 20) <= 1, "Keep the count inset beside the dragged divider")
            return width, self.element(entries, "Done", "Button")

        width, done = self.wait("resize-count", summary)
        middle = self.screen["height"] / 2
        try:
            self.divider_handle_screenshot("resize-count-grip", width, shown=True)
            for name, offset, distance in [("grip", 0, -300), ("list", -20, 300), ("count", 20, -90)]:
                start = width + offset
                self.run("swipe", f"{start},{middle}", f"{start + distance},{middle}", "--duration", "0.8", "--delta", "5")
                time.sleep(max(self.settle, 0.8))
                previous = width
                width, done = self.wait(f"resize-from-{name}", summary)
                if name == "grip":
                    require(abs(width - 280) <= 1, "Drag the selection grip to the minimum")
                elif name == "list":
                    require(abs(width - self.screen["width"] / 2) <= 1, "Drag from the list to half the window")
                else:
                    require(280 < width < previous - 50, "Drag from the count to an intermediate width")
                self.divider_handle_screenshot(f"resize-from-{name}", width, shown=True)
        finally:
            self.tap(done)
        self.wait("resize-detail", lambda entries: self.element(entries, chat, TITLE_ROLES))
        restored = self.wait("resize-done", lambda entries: self.element(entries, chat, "StaticText")["width"])
        require(abs(restored - width) <= 1, "Restore the conversation at the width chosen during selection")
        self.divider_handle_screenshot("resize-restored-grip", restored, shown=True)

    def verify_portrait_quick_switch(self):
        first_chat, next_chat = conversation_name(6), conversation_name(7)
        self.tap(self.wait("portrait-chat-tab", lambda entries: self.element(entries, "Chat", "RadioButton")))
        next_row = self.wait("portrait-next-conversation-row",
                             lambda entries: self.element(entries, next_chat, "StaticText"))
        self.tap(self.wait("portrait-first-conversation-row",
                           lambda entries: self.element(entries, first_chat, "StaticText")))
        back = self.wait("portrait-before-quick-switch", lambda entries: self.compact_detail(entries, first_chat))

        def tap_step(frame):
            return f"tap --point {frame['x'] + frame['width']/2},{frame['y'] + frame['height']/2}"

        self.run("ios", "batch",
                 "--step", tap_step(back), "--step", "sleep 0.20", "--step", tap_step(next_row))
        self.wait("portrait-after-quick-switch", lambda entries: self.compact_detail(entries, next_chat))

    def verify_conversation_row_menu(self):
        chat, neighbor = conversation_name(2), conversation_name(3)
        self.tap(self.wait("row-menu-chat-tab", lambda entries: self.element(entries, "Chat", "RadioButton")))
        self.wait("row-menu-row", lambda entries: self.element(entries, chat, "StaticText"))
        self.run("long-press", "--label", chat)
        self.tap(self.wait("row-menu", lambda entries: self.element(entries, "Delete", "Button")))
        self.run("screenshot", "--output", str(self.output / "row-menu-confirmation.png"))

        def confirmation(entries):
            self.element(entries, "Delete Conversation?", "StaticText")
            return self.element(entries, "Delete", "Button")

        self.tap(self.wait("row-menu-confirmation", confirmation))

        def deleted(entries):
            require(not any(item.get("label") == chat for item in entries), "Remove the deleted conversation")
            self.element(entries, neighbor, "StaticText")
            self.element(entries, "Conversations", "Heading")
            require(not any(item.get("label") in ("Done", "Delete Selected Conversations") for item in entries),
                    "Stay out of selection mode after deleting from the row menu")

        self.wait("row-menu-deleted", deleted)

    def verify_folded_message_menu(self):
        label = "Want to stop by the bookstore afterward?"
        self.run("ios", "fold", "open")
        self.tap(self.wait("fold-menu-chat", lambda entries: self.element(entries, "Chat")))
        self.tap(self.wait("fold-menu-row", lambda entries: self.element(entries, CHAT, "StaticText")))
        self.wait("fold-menu-composer", lambda entries: self.element(entries, "Message", "TextArea"))

        def open_menu(name):
            self.wait(f"{name}-bubble", lambda entries: self.element(entries, label, "StaticText"))
            self.run("long-press", "--label", label)
            self.wait(f"{name}-copy", lambda entries: self.element(entries, "Copy", "Button"))
            time.sleep(self.settle)

        try:
            open_menu("fold-menu-open")
            for posture in ("half", "open"):
                self.run("ios", "fold", posture)
                time.sleep(self.settle)
                copy, delete, previews = self.wait(f"fold-menu-{posture}", lambda entries: (
                    self.element(entries, "Copy", "Button"), self.element(entries, "Delete", "Button"),
                    [item.get("label") for item in entries if item.get("region", {}).get("label") == "Preview"
                     and item.get("value") in ("Sent", "Received")]))
                screenshot = self.output / f"fold-menu-{posture}.png"
                self.run("screenshot", "--output", str(screenshot))
                self.tap(self.wait(f"fold-menu-{posture}-dismiss", lambda entries:
                                   self.element(entries, "Dismiss context menu", "Button")))
                bubble, title = self.wait(f"fold-menu-{posture}-source", lambda entries: (
                    self.element(entries, label, "StaticText"), self.element(entries, CHAT, TITLE_ROLES)))
                require(all(text == label for text in previews),
                        f"Keep the lifted message after folding {posture}, got {previews!r}")
                require(copy["y"] >= bubble["y"] + bubble["height"] - 1,
                        f"Keep the menu below its original message after folding {posture}")
                require(title["x"] - 2 <= copy["x"] and delete["x"] + delete["width"] <= 869,
                        f"Keep the menu inside the detail pane after folding {posture}")
                x = round(copy["x"] + copy["width"] - 26)
                y = round(bubble["y"] + bubble["height"] / 2 - 4)
                pixels = subprocess.check_output([
                    "ffmpeg", "-v", "error", "-i", str(screenshot), "-vf",
                    f"scale=951:669,crop=8:8:{x}:{y},format=rgb24",
                    "-frames:v", "1", "-f", "rawvideo", "pipe:1",
                ], timeout=15)
                blue = sum(pixels[i] < 80 and pixels[i + 1] > 70 and pixels[i + 2] > 150
                           for i in range(0, len(pixels), 3))
                require(blue >= 16, f"Keep the lifted outgoing bubble's trailing edge after folding {posture}")
                if posture == "half":
                    open_menu("fold-menu-half-reopened")
        finally:
            self.run("ios", "fold", "open")

    def record_menu_action(self, name, action):
        """Record an action on the open conversation and return the video's frame reader."""
        video = self.output / f"{name}.mp4"
        recording = subprocess.Popen(self.command("record-video", "--fps", "60", "--output", str(video)),
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            time.sleep(1.5)
            action()
            time.sleep(1.2)
        finally:
            recording.send_signal(signal.SIGINT)
            recording.wait(timeout=30)

        def frames(filters, size):
            raw = subprocess.check_output(
                ["ffmpeg", "-v", "error", "-i", str(video), "-vf", filters, "-f", "rawvideo", "pipe:1"], timeout=60)
            return [raw[start:start + size] for start in range(0, len(raw) - size + 1, size)]
        return frames

    def require_single_pressed_text(self, name, label, label_frame, width):
        """Long-press a bubble on video and check the highlight draws its text once."""
        frames = self.record_menu_action(
            name, lambda: self.run("long-press", "--label", label, "--duration", "1.2"))
        pad = 6
        x, y = round(label_frame["x"] - pad), round(label_frame["y"] - pad)
        w, h = round(label_frame["width"] + 2 * pad), round(label_frame["height"] + 2 * pad)
        text = frames(f"scale={round(width)}:-1,crop={w}:{h}:{x}:{y},format=gray", w * h)
        brightness = [sum(frame) / len(frame) for frame in frames("scale=16:24,format=gray", 16 * 24)]
        require(len(text) == len(brightness) > 30, f"Expected a recorded press, got {len(text)} frames")
        # The highlight runs until the menu starts dimming the conversation.
        dimmed = next((index for index, value in enumerate(brightness) if value < brightness[0] - 4), None)
        require(dimmed is not None and dimmed > 10, "Expected the menu to dim the recorded conversation")
        dark = [sum(value < 96 for value in frame) for frame in text[:dimmed]]
        require(dark[0] > 0, "Expected the resting text in the recorded bubble")
        # The scaled preview grows the glyphs slightly. A second copy of the text roughly doubles them.
        worst = max(range(len(dark)), key=dark.__getitem__)
        require(dark[worst] <= dark[0] * 1.35,
                f"Draw the pressed bubble's text once, got {dark[worst]} dark pixels in frame {worst} "
                f"against {dark[0]} at rest")

    def require_single_dismissed_text(self, name, dismiss, resting, lifted, width):
        """Dismiss a moved message menu on video and check its text returns as one copy."""
        frames = self.record_menu_action(name, dismiss)
        # Watch the path between the lifted and resting text. Its leading part avoids outgoing bubbles.
        x = round(resting["x"])
        w = round(min(resting["width"], 110))
        top = round(min(resting["y"], lifted["y"]) - 4)
        h = round(max(resting["y"] + resting["height"], lifted["y"] + lifted["height"]) + 4) - top
        path = frames(f"scale={round(width)}:-1,crop={w}:{h}:{x}:{top},format=gray", w * h)
        require(len(path) > 60, f"Expected a recorded dismissal, got {len(path)} frames")

        def text_rows(frame):
            ink = sorted(frame)[len(frame) // 2] - 60
            return sum(sum(value < ink for value in frame[row * w:(row + 1) * w]) >= 2 for row in range(h))

        rows = [text_rows(frame) for frame in path]
        settled = rows[-1]
        require(settled > 0, "Expected the resting text after dismissing the menu")
        # The returning preview spans one line of text. A live copy fading in below it adds a second.
        worst = max(range(len(rows)), key=rows.__getitem__)
        require(rows[worst] <= settled * 1.35,
                f"Return the dismissed bubble's text as one copy, got {rows[worst]} text rows in frame {worst} "
                f"against {settled} at rest")

    def verify_message_menu(self):
        chat = conversation_name(6)
        incoming = RECENT_INCOMING

        def menu(entries):
            copy = self.element(entries, "Copy", "Button")
            delete = self.element(entries, "Delete", "Button")
            require(copy["y"] < delete["y"], "List Copy above Delete in the bubble menu")
            return copy, delete

        def open_menu(name, label, press=None):
            bubble = self.wait(f"{name}-bubble", lambda entries: self.element(entries, label, "StaticText"))
            (press or (lambda: self.run("long-press", "--label", label)))()
            copy, delete = self.wait(f"{name}-menu", menu)
            return copy, delete, bubble

        self.tap(self.wait("message-menu-chat-tab", lambda entries: self.element(entries, "Chat", "RadioButton")))
        self.tap(self.wait("message-menu-row", lambda entries: self.element(entries, chat, "StaticText")))
        self.wait("message-menu-detail", lambda entries: self.compact_detail(entries, chat))
        def bubble_color(name, label_frame):
            # Sample the bubble's padding beside its text, at one pixel per point.
            path = self.output / f"{name}.png"
            self.run("screenshot", "--output", str(path))
            x, y = round(label_frame["x"] - 7), round(label_frame["y"] + label_frame["height"] / 2)
            return subprocess.check_output([
                "ffmpeg", "-v", "error", "-i", str(path), "-vf",
                f"scale={round(width)}:-1,crop=1:1:{x}:{y},format=rgb24",
                "-frames:v", "1", "-f", "rawvideo", "pipe:1",
            ], timeout=15)

        # UIKit's own placement opens the menu above a bubble this low on the screen.
        edge_label = "A guide to walking trails around the city."
        resting_bubble, width = self.wait("message-menu-resting", lambda entries: (
            self.element(entries, edge_label, "StaticText"),
            max(item["frame"]["x"] + item["frame"]["width"] for item in entries)))
        resting_color = bubble_color("message-menu-resting", resting_bubble)
        copy, _, bubble = open_menu("message-menu-edge", edge_label, lambda: self.require_single_pressed_text(
            "message-menu-press", edge_label, resting_bubble, width))
        require(copy["y"] >= bubble["y"] + bubble["height"] - 1, "Open the bubble menu below the bubble")
        lifted_color = bubble_color("message-menu-lifted", bubble)
        require(all(abs(lifted - resting) <= 8 for lifted, resting in zip(lifted_color, resting_color)),
                f"Keep the lifted bubble's resting color, got {tuple(lifted_color)} from {tuple(resting_color)}")
        self.tap(self.wait("message-menu-dismiss",
                           lambda entries: self.element(entries, "Dismiss context menu", "Button")))
        # This bubble sits close enough to the composer that the menu moves it up.
        resting_incoming = self.wait("message-dismissal-resting",
                                     lambda entries: self.element(entries, incoming, "StaticText"))
        self.run("long-press", "--label", incoming)
        lifted, dismiss = self.wait("message-dismissal-menu", lambda entries: (
            menu(entries) and self.element(entries, incoming, "GenericElement"),
            self.element(entries, "Dismiss context menu", "Button")))
        require(lifted["y"] < resting_incoming["y"] - 8, "Move the bubble up to fit the menu below it")
        self.require_single_dismissed_text("message-menu-dismissal", lambda: self.tap(dismiss),
                                           resting_incoming, lifted, width)
        self.tap(open_menu("message-copy", incoming)[0])
        copied = subprocess.check_output(["xcrun", "simctl", "pbpaste", self.device], text=True, timeout=15)
        require(copied == incoming, f"Copy the bubble text, got {copied!r}")
        self.run("screenshot", "--output", str(self.output / "message-menu.png"))
        self.tap(open_menu("message-delete", LATEST_MESSAGE)[1])

        def deleted(entries):
            require(not any(item.get("label") == LATEST_MESSAGE for item in entries), "Remove the deleted bubble")
            last = self.element(entries, incoming, "StaticText")
            field = self.element(entries, "Message", "TextArea")
            require(0 < field["y"] - last["y"] - last["height"] <= 60,
                    "Close the gap above the composer after deleting the latest bubble")
            return self.element(entries, "Back")

        self.tap(self.wait("message-deleted", deleted))
        self.wait("message-deleted-preview", lambda entries: require(
            any(item.get("label") == chat and item.get("value") == incoming for item in entries),
            "Show the remaining latest message in the conversation row"))

    def verify_portrait_swipe_back(self):
        chat = conversation_name(6)

        def tabs(entries):
            return [item for item in entries if item["role"] == "RadioButton"
                    and item.get("label") in ("Home", "Chat")]

        def selected_tab(entries):
            self.element(entries, "Conversations", "Heading")
            require(len(tabs(entries)) == 2, "Show the tab bar with the portrait list")
            return (self.element(entries, "Chat", "RadioButton"),
                    max(item["frame"]["x"] + item["frame"]["width"] for item in entries))

        def tint_in_tab(name):
            # The selected tab is the only tinted content at the bottom of either pane.
            path = self.output / f"{name}.png"
            self.run("screenshot", "--output", str(path))
            crop = [round(tab[key]) for key in ("width", "height", "x", "y")]
            pixels = subprocess.check_output([
                "ffmpeg", "-v", "error", "-i", str(path), "-vf",
                f"scale={round(width)}:-1,crop={crop[0]}:{crop[1]}:{crop[2]}:{crop[3]},format=rgb24",
                "-frames:v", "1", "-f", "rawvideo", "pipe:1",
            ], timeout=15)
            return sum(blue - red > 75 and blue - green > 30
                       for red, green, blue in zip(pixels[::3], pixels[1::3], pixels[2::3]))

        self.tap(self.wait("swipe-back-chat-tab", lambda entries: self.element(entries, "Chat", "RadioButton")))
        tab, width = self.wait("swipe-back-list", selected_tab)
        visible = tint_in_tab("swipe-back-list")
        require(visible >= 100, "Expected the selected Chat tab to be tinted")
        self.tap(self.wait("swipe-back-row", lambda entries: self.element(entries, chat, "StaticText")))
        self.wait("swipe-back-detail", lambda entries: self.compact_detail(entries, chat))
        # Hold the list halfway on screen long enough to inspect it.
        swipe = subprocess.Popen(self.command("swipe", "2,400", f"{width * 0.75},400", "--duration", "4"),
                                 stdout=subprocess.DEVNULL)
        try:
            time.sleep(2)
            midway = tint_in_tab("swipe-back-midway")
            require(swipe.poll() is None, "Capture the swipe before it finishes")
            require(midway * 10 < visible, "Keep the tab bar hidden until the swipe back finishes")
        finally:
            swipe.wait(timeout=45)
        self.wait("swipe-back-returned", selected_tab)

    def verify_portrait_tab_bar(self):
        def bottom_tab(entries):
            self.element(entries, "Conversations", "Heading")
            tab = self.element(entries, "Chat")
            home = self.element(entries, "Home")
            row = self.element(entries, conversation_name(8), "StaticText")
            require(home["x"] < tab["x"], "Home must precede Chat")
            require(abs(home["y"] - tab["y"]) <= 2, "Home and Chat must share the bottom tab bar")
            require(tab["y"] >= row["y"] + row["height"], "The chat tab must be at the bottom")
            rows = [item["frame"] for item in entries if item["role"] == "StaticText"
                    and item.get("label") in CONVERSATION_NAMES]
            require(any(frame["y"] < tab["y"] + tab["height"] and frame["y"] + frame["height"] > tab["y"]
                        for frame in rows),
                    "A conversation row must extend behind the bottom tab bar")
            require(not any(item.get("label") in ("Toggle sidebar", "Hide Sidebar")
                            for item in entries), "Portrait must omit the sidebar button")
            return self.element(entries, CHAT, "StaticText")

        home_title = self.wait("portrait-initial-home", lambda entries: self.element(entries, "Home", "Heading"))
        home_first_row = self.wait("home-first-row", lambda entries: self.element(entries, "Item 1", "StaticText"))
        portrait_add = self.wait("portrait-home-add", lambda entries: self.element(entries, "Add Item", "Button"))
        require(abs(portrait_add["y"] + portrait_add["height"] / 2 - home_title["y"] - home_title["height"] / 2) <= 8
                and portrait_add["x"] > home_title["x"] + home_title["width"],
                "Place the Home add button to the right of the navigation title in portrait")
        self.tap(portrait_add)
        self.tap(home_first_row)
        def home_item_detail(entries):
            self.element(entries, "Item 1", "Heading")
            require(not any(item.get("label") == "Add Item" for item in entries),
                    "The Home add button belongs to the list")

        self.wait("home-item-detail", home_item_detail)
        self.tap(self.wait("home-item-back", lambda entries: self.element(entries, "Back", "Button")))
        self.wait("home-list-restored", lambda entries: self.element(entries, "Item 1", "StaticText"))
        self.run("swipe", "320,775", "320,250", "--duration", "0.4")
        self.wait("home-scrolled-rows", lambda entries: self.element(entries, "Item 20", "StaticText"))
        self.run("swipe", "320,250", "320,775", "--duration", "0.4")
        self.tap(self.wait("portrait-chat-from-home", lambda entries: self.element(entries, "Chat", "RadioButton")))
        chat_first_row = self.wait("portrait-bottom-tab", bottom_tab)
        require(abs(home_first_row["width"] - chat_first_row["width"]) <= 2,
                "Use the full list width for Chat rows when no conversation is selected")
        chat_title = self.wait("portrait-chat-title", lambda entries: self.element(entries, "Conversations", "Heading"))
        require(chat_title["x"] <= 32, "Keep the Conversations title at the leading edge with bottom tabs")
        home_center = home_title["x"] + home_title["width"] / 2
        list_center = home_first_row["x"] + home_first_row["width"] / 2
        require(abs(home_center - list_center) <= 2 and abs(home_title["y"] - chat_title["y"]) <= 2,
                "Center the standard Home title at the Chat title’s height in portrait")
        def minimized_tab(entries):
            require(not any(item["role"] == "RadioButton" and item.get("label") in ("Home", "Chat")
                            for item in entries), "Minimize the full tab bar while scrolling down")

        self.run("swipe", "180,775", "180,200", "--duration", "0.45")
        self.wait("portrait-tab-minimized", minimized_tab)
        self.run("screenshot", "--output", str(self.output / "portrait-minimized-tab.png"))
        def expanded_mid_list(entries):
            self.element(entries, "Home", "RadioButton")
            self.element(entries, "Chat", "RadioButton")
            require(not any(item.get("label") == CHAT for item in entries),
                    "Expand the tab bar without returning to the top of the list")

        self.run("swipe", "180,500", "180,560", "--duration", "0.45")
        self.wait("portrait-tab-expanded-mid-list", expanded_mid_list)
        self.run("swipe", "180,200", "180,815", "--duration", "0.4")
        self.wait("portrait-tab-expanded-after-scroll", bottom_tab)
        self.tap(self.wait("portrait-home-tab", lambda entries: self.element(entries, "Home")))

        def home_screen(entries):
            self.element(entries, "Home", "Heading")
            require(not any(item.get("label") == "Conversations" for item in entries),
                    "The Home tab must replace the conversation list")
            return self.element(entries, "Chat")

        self.tap(self.wait("portrait-home-screen", home_screen))
        # Pull the list down to reveal the search bar that selection mode removes.
        self.run("swipe", "180,300", "180,560", "--duration", "0.6")
        self.wait("portrait-search-revealed", self.conversation_search_field)
        before_selection = self.wait("portrait-chat-restored", bottom_tab)
        self.tap(self.wait("portrait-select", lambda entries: self.element(entries, "Select", "Button")))
        self.tap(self.wait("portrait-check-row", lambda entries: self.element(entries, CHAT, "StaticText")))

        def portrait_trash(entries):
            done = self.element(entries, "Done", "Button")
            trash = self.element(entries, "Delete Selected Conversations", "Button")
            row = self.element(entries, CHAT, "StaticText")
            require(not any(item["role"] == "TextField" for item in entries),
                    "Hide search during conversation selection")
            require(before_selection["y"] - row["y"] >= 40,
                    "Remove the space reserved for the hidden search bar")
            title = self.element(entries, "Conversations", "Heading")
            require(abs(trash["y"] - done["y"]) <= 2 and done["y"] < 100
                    and title["x"] + title["width"] <= done["x"] and done["x"] + done["width"] <= trash["x"],
                    "With bottom tabs, place Done and then trash at the trailing edge of the navigation bar")
            require(title["x"] <= 32, "Keep the Conversations title at the leading edge in selection mode")
            self.element(entries, "Chat", "RadioButton")
            return done

        self.tap(self.wait("portrait-navigation-trash", portrait_trash))
        def after_done(entries):
            require(not any(item["role"] == "TextField" for item in entries),
                    "Return from selection with search hidden above the list")
            return bottom_tab(entries)

        self.wait("portrait-chat-after-done", after_done)
        self.run("swipe", "180,300", "180,560", "--duration", "0.6")

        def search_restored(entries):
            self.conversation_search_field(entries)
            row = bottom_tab(entries)
            require(abs(row["y"] - before_selection["y"]) <= 1,
                    "Restore the search bar and row position after selection")
            return row

        initial_row = self.wait("portrait-search-after-done", search_restored)
        self.tap(initial_row)

        self.wait("portrait-detail", self.compact_detail)
        self.run("ios", "rotate", "landscape-left")
        time.sleep(self.settle)
        self.wait("landscape-preserved-detail", self.detail)
        self.run("ios", "rotate", "portrait")
        time.sleep(self.settle)
        self.tap(self.wait("portrait-preserved-detail", self.compact_detail))
        restored_row = self.wait("portrait-deselected", bottom_tab)
        require(abs(restored_row["y"] - initial_row["y"]) <= 1, "Returning must preserve list position")
        self.run("screenshot", "--output", str(self.output / "portrait-chat-tab-underlap.png"))
        expanded_tab = self.wait("portrait-expanded-tab", lambda entries: self.element(entries, "Chat", "RadioButton"))
        for _ in range(4):
            self.run("swipe", "180,775", "180,190", "--duration", "0.4")

        def chat_last_row(entries):
            last = self.element(entries, conversation_name(40), "StaticText")
            require(last["y"] + last["height"] <= expanded_tab["y"] + 2,
                    "The final Chat row must scroll above the bottom tab bar")

        self.wait("portrait-chat-last-row", chat_last_row)
        for _ in range(4):
            self.run("swipe", "180,200", "180,815", "--duration", "0.4")
        self.wait("portrait-chat-scroll-restored", bottom_tab)
        self.run("ios", "rotate", "landscape-left")
        time.sleep(self.settle)
        def sidebar_button(entries):
            for label in ("Hide Sidebar", "Toggle sidebar"):
                if any(item.get("label") == label for item in entries):
                    return label, self.element(entries, label, "Button")
            raise RuntimeError("Expected a sidebar control in landscape")

        label, frame = self.wait("landscape-sidebar-button", sidebar_button)
        if label == "Hide Sidebar":
            self.tap(frame)
        def settled_sidebar_button(entries):
            button = self.element(entries, "Toggle sidebar", "Button")
            require(abs(button["width"] - 40) <= 1 and abs(button["height"] - 40) <= 1,
                    "Wait for the sidebar control to finish resizing before tapping it")
            return button

        chat_button = self.wait("landscape-chat-sidebar-closed", settled_sidebar_button)
        self.tap(chat_button)

        def sidebar_tabs(entries):
            self.element(entries, "Hide Sidebar", "Button")
            self.element(entries, "Chat", "StaticText")
            self.element(entries, "Home", "StaticText")

        self.wait("landscape-sidebar", sidebar_tabs)
        self.run("ios", "rotate", "portrait")
        time.sleep(self.settle)
        self.wait("portrait-bottom-tab-restored", bottom_tab)
        self.tap(self.wait("portrait-home-before-rotation", lambda entries: self.element(entries, "Home", "RadioButton")))
        self.run("ios", "rotate", "landscape-left")
        time.sleep(self.settle)
        label, frame = self.wait("landscape-home-sidebar-control", sidebar_button)
        if label == "Hide Sidebar":
            self.tap(frame)

        def home_sidebar_button(entries):
            self.element(entries, "Home", "Heading")
            button = self.element(entries, "Toggle sidebar", "Button")
            require(abs(button["x"] - chat_button["x"]) <= 2 and abs(button["y"] - chat_button["y"]) <= 2,
                    "Align the Home sidebar button with the Chat sidebar button")
            return button

        self.tap(self.wait("landscape-home-sidebar-closed", home_sidebar_button))
        self.wait("landscape-home-sidebar-open", lambda entries: self.element(entries, "Hide Sidebar", "Button"))
        def add_button(entries):
            return self.element(entries, "Add Item", "Button")

        def visible_home_row(entries):
            rows = [item for item in entries if item["role"] == "StaticText"
                    and (item.get("label") or "").startswith("Item ")
                    and 220 <= item["frame"]["y"] <= 340]
            require(rows, "Expected a visible Home row to compare scroll position")
            return rows[0]

        anchor = self.wait("home-before-add", visible_home_row)
        for number in (22, 23):
            self.tap(self.wait(f"home-add-{number}", add_button))
            row = self.wait(f"home-after-add-{number}",
                            lambda entries: self.element(entries, anchor["label"], "StaticText"))
            require(abs(row["y"] - anchor["frame"]["y"]) <= 1, "Adding a Home item must keep the scroll position")

        self.run("swipe", "600,530", "600,180", "--duration", "0.25")

        def added_rows(entries):
            self.element(entries, "Item 21", "StaticText")
            return self.element(entries, "Item 23", "StaticText")

        added_row = self.wait("home-added-rows", added_rows)
        self.tap(added_row)
        self.wait("home-added-item-detail", lambda entries: self.element(entries, "Item 23", "Heading"))
        self.tap(self.wait("home-added-item-back", lambda entries: self.element(entries, "Back")))
        self.wait("home-added-item-list", lambda entries: self.element(entries, "Item 23", "StaticText"))


    def verify_scrolled_reselection(self):
        # Start from the landscape Chat list with nothing selected and the list at the top.
        # Select a row, scroll the row above it under the navigation bar, then tap the
        # selected row twice: once to deselect, and again while the tiled sidebar opens.
        target = conversation_name(3)
        above = conversation_name(2)
        self.tap(self.wait("reselect-row", lambda entries: self.element(entries, target, "StaticText")))
        self.wait("reselect-opened", lambda entries: self.element(entries, target, TITLE_ROLES))
        time.sleep(1.5)
        row = self.wait("reselect-before-scroll", lambda entries: self.element(entries, target, "StaticText"))
        x = row["x"] + row["width"] / 2
        # A slow drag scrolls by its length without momentum.
        self.run("swipe", f"{x},{row['y'] + 240}", f"{x},{row['y'] + 70}", "--duration", "3")
        time.sleep(1)

        def scrolled(entries):
            row = self.element(entries, target, "StaticText")
            previous = self.element(entries, above, "StaticText")
            header = self.element(entries, "Conversations", "Heading")
            bar_bottom = header["y"] + header["height"] + 20
            require(previous["y"] < bar_bottom < row["y"] + row["height"] / 2,
                    f"Scroll {above} under the navigation bar while {target} stays visible")
            return row

        row = self.wait("reselect-scrolled", scrolled)
        point = f"{row['x'] + row['width'] / 2},{row['y'] + row['height'] / 2}"
        self.run("ios", "batch", "--step", f"tap --point {point}", "--step", "sleep 0.15",
                 "--step", f"tap --point {point}")
        time.sleep(2)

        def reselected(entries):
            headings = [entry.get("label") for entry in entries
                        if entry["role"] in TITLE_ROLES and entry.get("label") in CONVERSATION_NAMES]
            require(headings == [target],
                    f"Tapping {target} during deselection must reopen it (detail headings: {headings})")
            self.element(entries, "Expand Conversation", "Button")

        self.wait("reselected", reselected)
        print(f"Scrolled reselection passed: {target} reopened.")

    def verify_chat_sidebar_titles(self, native_overlay=False):
        def closed_layout(entries, selected=True, expanded=False):
            leading_title = self.element(entries, CHAT if expanded else "Conversations", TITLE_ROLES)
            if selected:
                require(sum(entry.get("label") == CHAT and entry["role"] in TITLE_ROLES for entry in entries) == 1,
                        "Show exactly one conversation detail heading")
            sidebar_buttons = [entry for entry in entries if entry["role"] == "Button"
                               and entry.get("label") in ("Toggle sidebar", "Hide Sidebar")]
            if expanded:
                require(not sidebar_buttons, "The sidebar button leaves with the list")
                require(0 <= leading_title["x"] <= 32, "Keep the detail title inside the expanded pane")
            else:
                require(len(sidebar_buttons) == 1, "Show one standard sidebar button beside the list title")
                sidebar = self.element(entries, "Toggle sidebar", "Button")
                gap = leading_title["x"] - (sidebar["x"] + sidebar["width"])
                require(abs(gap - 16) <= 2,
                        f"Match the Home sidebar title gap of 16 pt (got {gap:g} pt)")
                sidebar_center = sidebar["y"] + sidebar["height"] / 2
                require(abs(leading_title["y"] + leading_title["height"] / 2 - sidebar_center) <= 2,
                        "Align the list title with the sidebar button")
                if selected:
                    detail = self.element(entries, CHAT, TITLE_ROLES)
                    require(abs(center_y(detail) - center_y(leading_title)) <= 2,
                            "Keep the detail and list titles at the same height")
            if not selected:
                return self.element(entries, CHAT, "StaticText")
            button = self.element(entries, "Show Conversations" if expanded else "Expand Conversation", "Button")
            message = self.element(entries, RECENT_INCOMING, "StaticText")
            reply = self.element(entries, LATEST_MESSAGE, "StaticText")
            require(message["x"] < reply["x"] and reply["x"] + reply["width"] < button["x"],
                    "Align incoming and outgoing messages on opposite sides before the toolbar")
            return button, message

        first_row = lambda entries: self.element(entries, CHAT, "StaticText")
        closed_row = self.wait("chat-title-row", lambda entries: closed_layout(entries, selected=False))
        self.tap(self.wait("chat-open-tiled-sidebar", lambda entries: self.element(entries, "Toggle sidebar", "Button")))
        hide = self.wait("chat-tiled-sidebar", lambda entries: self.element(entries, "Hide Sidebar", "Button"))
        open_row = self.wait("chat-tiled-sidebar-row", first_row)
        require(abs(open_row["y"] - closed_row["y"]) <= 2,
                f"Keep the first row at the same height with the tiled sidebar open ({closed_row['y']} vs {open_row['y']})")
        self.tap(hide)
        self.tap(self.wait("chat-title-row-restored", lambda entries: closed_layout(entries, selected=False)))
        self.wait("chat-titles-before-sidebar", closed_layout)
        if native_overlay:
            self.verify_overlay_selection()
        self.tap(self.wait("chat-open-sidebar", lambda entries: self.element(entries, "Toggle sidebar", "Button")))
        self.tap(self.wait("chat-tiled-sidebar-cleared-selection", lambda entries: self.list_only(entries, True)))
        expand, message = self.wait("chat-titles-after-sidebar", closed_layout)
        self.tap(expand)
        restore, expanded_message = self.wait(
            "chat-expanded-title", lambda entries: closed_layout(entries, expanded=True)
        )
        require(all(abs(message[key] - expanded_message[key]) <= 2 for key in ("y", "height")),
                "Keep the first message at the same height during expansion")
        if native_overlay:
            self.verify_overlay_selection(expanded=True)
        self.tap(restore)
        _, restored_message = self.wait("chat-restored-titles", closed_layout)
        require(all(abs(message[key] - restored_message[key]) <= 2 for key in message),
                "Restore the message to its original position and size")

    def verify_divider_after_contact(self):
        """Start with Alex Morgan selected on the unfolded landscape-left Duo at default text size."""
        scale = max(1, self.settle / 0.6)
        phases = (
            ("reselected", ((44, 48, 0.45), (430, 116, 1.6))),
            ("restored", ((902, 148, 0.5), (902, 148, 1))),
            ("contact-closed", ((495, 48, 0.8), (80, 48, 1))),
        )
        for repeat in range(3):
            for name, taps in phases:
                steps = []
                for x, y, delay in taps:
                    steps += ["--step", f"tap --x {x} --y {y}", "--step", f"sleep {delay * scale}"]
                self.run("ios", "batch", *steps)
                screenshot = self.output / f"divider-{repeat}-{name}.png"
                self.run("screenshot", "--output", str(screenshot))
                verify_conversation_divider_screenshot(screenshot)
        self.run("swipe", "--from", "200,500", "--to", "200,200", "--duration", "1")
        time.sleep(self.settle)
        screenshot = self.output / "divider-scrolled.png"
        self.run("screenshot", "--output", str(screenshot))
        verify_conversation_divider_screenshot(screenshot)
        self.run("swipe", "--from", "200,120", "--to", "200,640", "--duration", "2")
        time.sleep(self.settle)

    def verify_contact_details(self):
        """Start from the landscape Chat list with no conversation open."""
        contact_buttons = ("Call", "FaceTime", "Mail")

        def title_capsule(entries, contact_shown=False):
            title = self.element(entries, CHAT, "Button")
            require(contact_shown or not any(item.get("label") == CHAT and item["role"] == "Heading"
                                             for item in entries),
                    "Show the conversation title only as the capsule button")
            require(title["height"] >= 36, "Draw the conversation title as a glass capsule")
            require(title["width"] >= 30 + 8 + 40, "Show the avatar beside the name in the title capsule")
            return title

        def contact(entries, beside=None):
            buttons = [self.element(entries, label, "Button") for label in contact_buttons]
            require(len({round(button["y"]) for button in buttons}) == 1,
                    "Lay out call, video and mail in one row")
            self.element(entries, "Close", "Button")
            require(not any(item.get("label") == "Edit" and item["role"] == "Button" for item in entries),
                    "Keep the Edit button out of contact details")
            self.element(entries, f"mobile, {CONTACT_PHONE}")
            for label in ("Hide Alerts", "Send Read Receipts"):
                self.element(entries, label, "CheckBox")
            require(any(item.get("label") == CHAT and item["role"] == "Heading" for item in entries),
                    "Show the contact name as the card heading")
            require(not any(item.get("label") in ("Info", "Backgrounds", "Photos", "Links")
                            or item["role"] in ("TabGroup", "SegmentedControl") for item in entries),
                    "Show no Info, Backgrounds, Photos and Links picker in the contact details")
            if beside:
                require(buttons[0]["x"] >= beside["x"] + beside["width"],
                        "Show the contact in a column beside the conversation")
            return self.element(entries, "Close", "Button")

        def contact_closed(entries):
            require(not any(item.get("label") in contact_buttons for item in entries),
                    "Close the contact details")
            return title_capsule(entries)

        size_labels = ("Expand Conversation", "Show Conversations")

        def inspector(entries):
            close = contact(entries, beside=title_capsule(entries, contact_shown=True))
            require(not any(item.get("label") in size_labels for item in entries),
                    "Hide the expand button while the contact is shown")
            call = self.element(entries, "Call", "Button")
            messages = [item["frame"] for item in entries if item.get("value") in ("Sent", "Received")]
            require(messages and all(frame["x"] + frame["width"] <= call["x"] for frame in messages),
                    "Keep messages visible beside the contact")
            require(min(frame["x"] for frame in messages) >= 0,
                    "Keep the conversation's leading edge on screen beside the contact")
            # Messages leaves the same margin beside the contact as at the conversation's leading edge.
            column = min((item["frame"] for item in entries if item["role"] == "Group"
                          and item["frame"]["x"] <= call["x"] < item["frame"]["x"] + item["frame"]["width"]),
                         key=lambda frame: frame["width"])
            sent = [item["frame"] for item in entries if item.get("value") == "Sent"]
            received = [item["frame"] for item in entries if item.get("value") == "Received"]
            trailing_gap = column["x"] - max(frame["x"] + frame["width"] for frame in sent)
            leading_gap = min(frame["x"] for frame in received)
            require(abs(trailing_gap - leading_gap) <= 2,
                    f"Leave the leading margin between outgoing bubbles and the contact "
                    f"({trailing_gap:g} pt beside the contact, {leading_gap:g} pt at the leading edge)")
            return close

        def inspector_closed(entries):
            self.element(entries, "Conversations", "Heading")
            self.element(entries, "Expand Conversation", "Button")
            return contact_closed(entries)

        self.tap(self.wait("contact-list", lambda entries: self.element(entries, CHAT, "StaticText")))
        title = self.wait("contact-title", title_capsule)
        self.run("screenshot", "--output", str(self.output / "contact-title.png"))
        self.tap(title)
        close = self.wait("contact-inspector", inspector)
        self.run("screenshot", "--output", str(self.output / "contact-inspector.png"))
        verify_contact_colors(self.output / "contact-inspector.png", self.output / "contact-inspector.json")
        self.tap(close)
        self.tap(self.wait("contact-inspector-closed", inspector_closed))
        self.wait("contact-inspector-again", inspector)
        # Tapping the title capsule again closes the contact.
        self.tap(self.wait("contact-title-toggle", lambda entries: title_capsule(entries, contact_shown=True)))
        self.wait("contact-title-toggled", inspector_closed)
        self.tap(self.wait("contact-expand", lambda entries: self.element(entries, "Expand Conversation", "Button")))
        self.wait("contact-expanded", lambda entries: self.element(entries, "Show Conversations", "Button"))
        self.tap(self.wait("contact-expanded-title", title_capsule))
        close = self.wait("contact-inspector-from-expanded", inspector)
        self.run("screenshot", "--output", str(self.output / "contact-inspector-expanded.png"))
        self.tap(self.wait("contact-expanded-title-toggle", lambda entries: title_capsule(entries, contact_shown=True)))

        def expanded_closed(entries):
            require(not any(item.get("label") == "Conversations" and item["role"] == "Heading" for item in entries),
                    "Keep the conversation expanded after closing the contact")
            return self.element(entries, "Show Conversations", "Button"), contact_closed(entries)

        restore, _ = self.wait("contact-expanded-closed", expanded_closed)
        self.tap(restore)
        self.wait("contact-restored", inspector_closed)
        self.run("ios", "rotate", "portrait")
        time.sleep(self.settle)
        self.tap(self.wait("contact-portrait-title", title_capsule))
        close = self.wait("contact-portrait-inspector", lambda entries: contact(
            entries, beside=self.element(entries, "Message", "TextArea")
        ))
        require(close["x"] > self.screen["width"] / 2 - 30 and close["y"] < 80,
                "Show a full-height trailing contact inspector in inner portrait")
        self.run("screenshot", "--output", str(self.output / "contact-portrait-inspector.png"))
        verify_contact_colors(self.output / "contact-portrait-inspector.png", self.output / "contact-portrait-inspector.json")
        self.tap(close)
        self.wait("contact-portrait-inspector-closed", lambda entries: (
            self.latest_message_above_composer(entries), contact_closed(entries)
        ))
        self.run("ios", "rotate", "landscape-left")

    def verify_detail_push(self):
        conversation = conversation_name(5)
        action = "Open Meeting Place"

        def messages(entries):
            self.element(entries, conversation, TITLE_ROLES)
            self.element(entries, "Expand Conversation", "Button")
            return self.element(entries, action, "Button")

        before = self.wait("push-list-before", lambda entries: self.element(entries, conversation, "StaticText"))
        self.wait("push-latest-message", self.latest_message_above_composer)
        self.run("swipe", "680,170", "680,565", "--duration", "0.2")
        self.tap(self.wait("push-source", messages))

        def destination(entries):
            self.element(entries, "Conversations", "Heading")
            row = self.element(entries, conversation, "StaticText")
            require(row == before, "The selected row must stay in place during the detail push")
            title = self.element(entries, "Meeting Place", "Heading")
            location = self.element(entries, "2 p.m. at the station entrance", "StaticText")
            require(min(title["x"], location["x"]) >= row["x"] + row["width"],
                    "The pushed screen must stay to the right of the conversation list")
            return self.element(entries, "Back")

        self.tap(self.wait("push-destination", destination))
        self.tap(self.wait("push-back-to-messages", messages))
        self.wait("push-destination-again", destination)
        other = conversation_name(6)
        self.tap(self.wait("push-other-conversation", lambda entries: self.element(entries, other, "StaticText")))

        def new_conversation(entries):
            self.element(entries, other, TITLE_ROLES)
            self.latest_message_above_composer(entries)
            self.element(entries, "Expand Conversation", "Button")
            require(not any(item.get("label") in ("Meeting Place", "Back") for item in entries),
                    "A new conversation must start at its message screen")

        self.wait("push-new-conversation", new_conversation)

    def exercise(self, native_overlay=False):
        row = self.wait("01-list", lambda entries: self.list_only(entries, False))
        self.tap(row)
        button = self.wait("02-detail", self.detail)
        self.tap(button)
        expanded_button = self.wait("03-expanded", lambda entries: self.detail(entries, True))
        require(abs(button["x"] - expanded_button["x"]) <= 4, "Keep the size button in place")
        if native_overlay:
            self.verify_overlay_selection(expanded=True)
        self.tap(expanded_button)
        self.wait("04-restored", self.detail)
        self.run("screenshot", "--output", str(self.output / "detail.png"))
        for repeat in range(3):
            row = self.wait(f"05-selected-{repeat}", lambda entries: self.element(entries, CHAT, "StaticText"))
            self.tap(row)
            row = self.wait(f"06-cleared-{repeat}", lambda entries: self.list_only(entries, True))
            self.tap(row)
            self.wait(f"07-reselected-{repeat}", self.detail)
        if native_overlay:
            self.verify_overlay_selection()
        self.tap(self.wait("08-toggle", lambda entries: self.element(entries, "Toggle sidebar", "Button")))
        self.wait("09-sidebar-clears-selection", lambda entries: self.list_only(entries, True))
        self.verify_scrolled_rows()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", type=Path, default=ROOT)
    parser.add_argument("--device", help="Booted iPhone Duo simulator UDID with the app open")
    parser.add_argument("--output", type=Path, default=Path("/tmp/sidebar-chat-verification"))
    parser.add_argument("--record", action="store_true")
    parser.add_argument("--native-overlay", action="store_true", help="Also test UIKit edge gestures")
    parser.add_argument("--soft-edge-screenshot", type=Path, help="Check the light-mode title overlap screenshot")
    parser.add_argument("--home-soft-edge-screenshot", type=Path, help="Check the dark-mode Home title overlap screenshot")
    parser.add_argument("--bubble-toolbar-screenshots", nargs="+", type=Path, help="Check the light-mode gap beside the toolbar")
    parser.add_argument("--detail-rotation-video", type=Path, help="Check for blank frames in an open conversation rotation")
    parser.add_argument("--detail-soft-edge-video", type=Path, help="Check the light-mode detail title during scrolling")
    parser.add_argument("--conversation-divider-screenshots", nargs="+", type=Path,
                        help="Check the full-height divider in unfolded landscape split conversations")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--chat-inputs", action="store_true", help="Check search and local send from the portrait Chat list")
    mode.add_argument("--chat-keyboard-focus", action="store_true", help="Check keyboard tracking with a conversation open in landscape")
    mode.add_argument("--chat-search-dismissal", action="store_true", help="Check closing search clears matching and unmatched filters in landscape")
    mode.add_argument("--chat-rotation", action="store_true", help="Check for a blank Chat list after rotating during scrolling")
    mode.add_argument("--conversation-preview", action="store_true", help="Check the latest-message preview across layouts")
    mode.add_argument("--compact-row-margins", action="store_true", help="Check full-width row margins in both orientations and selection mode")
    mode.add_argument("--chat-separators", action="store_true", help="Check Chat separator endpoints with or without the sidebar and in split detail")
    mode.add_argument("--split-minimum-width", action="store_true", help="Compare the dragged split list width with the native sidebar")
    mode.add_argument("--divider-handle", action="store_true",
                      help="Drag the divider grip and check the detail, reopening and expansion")
    mode.add_argument("--portrait-quick-switch", action="store_true", help="Open a second conversation while returning to the portrait list")
    mode.add_argument("--conversation-row-menu", action="store_true",
                      help="Delete a conversation from its row's context menu in the portrait Chat list")
    mode.add_argument("--message-menu", action="store_true",
                      help="Copy and delete bubbles from the portrait Chat conversation")
    mode.add_argument("--folded-message-menu", action="store_true",
                      help="Keep a message menu anchored while folding and unfolding in landscape")
    mode.add_argument("--portrait-swipe-back", action="store_true",
                      help="Check the tab bar stays hidden while swiping back to the portrait list")
    mode.add_argument("--portrait-tab-bar", action="store_true", help="Check Duo inner display navigation placement")
    mode.add_argument("--chat-sidebar-titles", action="store_true", help="Check landscape title alignment across sidebar visibility changes")
    mode.add_argument("--sidebar-resume", action="store_true", help="Check sidebar visibility after foregrounding Taylor Reed")
    mode.add_argument("--folded-detail", action="store_true", help="Check Avery Brooks across Duo hinge changes")
    mode.add_argument("--conversation-deletion", action="store_true", help="Delete sample chats 5 and 6 from the simulator")
    mode.add_argument("--two-finger-selection", action="store_true", help="Check two-finger conversation selection")
    mode.add_argument("--checkmark-drag", action="store_true", help="Check one-finger selection across checkmarks")
    mode.add_argument("--contact-details", action="store_true",
                      help="Open the contact from the conversation title capsule in landscape and portrait")
    mode.add_argument("--divider-after-contact", action="store_true",
                      help="From selected Alex Morgan in landscape-left, repeat sidebar, resize and contact transitions")
    mode.add_argument("--detail-push", action="store_true", help="Verify a message action pushes only inside detail from chat 5")
    mode.add_argument("--rows-only", action="store_true", help="Only check the scrolled list")
    mode.add_argument("--scrolled-reselection", action="store_true",
                      help="Reselect a scrolled conversation while the tiled sidebar opens")
    parser.add_argument("--settle", type=float, default=0.6, help="Seconds to wait after each tap")
    args = parser.parse_args()
    source_rules(args.source_root)
    for screenshot in args.conversation_divider_screenshots or []:
        verify_conversation_divider_screenshot(screenshot)
    if args.soft_edge_screenshot:
        verify_soft_edge_screenshot(args.soft_edge_screenshot)
    if args.home_soft_edge_screenshot:
        verify_soft_edge_screenshot(args.home_soft_edge_screenshot, home=True)
    for screenshot in args.bubble_toolbar_screenshots or []:
        verify_bubble_toolbar_gap(screenshot)
    if args.detail_rotation_video:
        verify_detail_rotation_video(args.detail_rotation_video)
    if args.detail_soft_edge_video:
        verify_detail_soft_edge_video(args.detail_soft_edge_video)
    if args.device:
        require(args.settle >= 0, "--settle must be non-negative")
        journey = Journey(args.device, args.output.resolve(), args.settle)
        recording = None
        if args.record:
            recording = subprocess.Popen(journey.command(
                "record-video", "--fps", "60", "--quality", "100", "--output", str(journey.output / "transitions.mp4")
            ))
        try:
            if args.chat_inputs:
                journey.verify_chat_inputs()
            elif args.chat_keyboard_focus:
                journey.verify_chat_keyboard_focus()
            elif args.chat_search_dismissal:
                journey.verify_chat_search_dismissal()
            elif args.chat_rotation:
                journey.verify_chat_rotation()
            elif args.conversation_preview:
                journey.verify_conversation_preview()
            elif args.compact_row_margins:
                journey.verify_compact_row_margins()
            elif args.chat_separators:
                journey.verify_chat_separators()
            elif args.split_minimum_width:
                journey.verify_split_minimum_width()
            elif args.divider_handle:
                journey.verify_divider_handle()
            elif args.portrait_quick_switch:
                journey.verify_portrait_quick_switch()
            elif args.conversation_row_menu:
                journey.verify_conversation_row_menu()
            elif args.message_menu:
                journey.verify_message_menu()
            elif args.folded_message_menu:
                journey.verify_folded_message_menu()
            elif args.portrait_swipe_back:
                journey.verify_portrait_swipe_back()
            elif args.portrait_tab_bar:
                journey.verify_portrait_tab_bar()
            elif args.chat_sidebar_titles:
                journey.verify_chat_sidebar_titles(native_overlay=args.native_overlay)
            elif args.sidebar_resume:
                journey.verify_sidebar_resume()
            elif args.folded_detail:
                journey.verify_folded_detail()
            elif args.conversation_deletion:
                journey.verify_conversation_deletion()
            elif args.two_finger_selection:
                journey.verify_two_finger_selection()
            elif args.checkmark_drag:
                journey.verify_checkmark_drag()
            elif args.contact_details:
                journey.verify_contact_details()
            elif args.divider_after_contact:
                journey.verify_divider_after_contact()
            elif args.detail_push:
                journey.verify_detail_push()
            elif args.rows_only:
                journey.verify_scrolled_rows()
            elif args.scrolled_reselection:
                journey.verify_scrolled_reselection()
            else:
                journey.exercise(native_overlay=args.native_overlay)
        finally:
            if recording and recording.poll() is None:
                recording.send_signal(signal.SIGINT)
                recording.wait(timeout=20)
    print("Verification passed.")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, subprocess.SubprocessError) as error:
        raise SystemExit(str(error)) from error
