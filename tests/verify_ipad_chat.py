#!/usr/bin/env python3
"""Check Chat from a fresh Home launch on an 11-inch iPad Pro, full screen."""
import argparse
from pathlib import Path
import time

from verify import Journey, require


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--output", type=Path, default=Path("/tmp/sidebar-chat-ipad"))
    args = parser.parse_args()
    journey = Journey(args.device, args.output, 0.8)

    def tap(name, label, role="Button"):
        journey.tap(journey.wait(name, lambda entries: journey.element(entries, label, role)))

    def rotate(orientation):
        journey.run("ios", "rotate", orientation)
        time.sleep(1)

    def check_header(entries):
        tabs = [journey.element(entries, label, "RadioButton") for label in ("Home", "Chat")]
        toggle = journey.element(entries, "Toggle sidebar", "Button")
        title = journey.element(entries, "Jamie Chen", "Button")
        heading = journey.element(entries, "Conversations", "Heading")
        select = journey.element(entries, "Select", "Button")
        search = journey.conversation_search_field(entries)["frame"]
        row = journey.element(entries, "Alex Morgan", "StaticText")
        require(max(item["y"] + item["height"] for item in [*tabs, toggle])
                <= min(item["y"] for item in [title, heading, select, search]),
                "Keep both column headers clear of the tabs")
        require(heading["x"] + heading["width"] <= select["x"]
                and select["x"] + select["width"] <= row["x"] + row["width"] <= title["x"],
                "Keep Select and the contact button on their own sides of the divider")
        require(select["y"] + select["height"] <= search["y"]
                and search["y"] + search["height"] <= row["y"] + 1
                and row["x"] <= search["x"] < search["x"] + search["width"] <= row["x"] + row["width"],
                "Keep search between the header and the first row")
        return select

    def verify_controls(name):
        select = journey.wait(name, check_header)
        journey.run("screenshot", "--output", str(args.output / f"{name}.png"))
        journey.tap(select)
        tap(name + "-done", "Done")
        journey.wait(name + "-restored", check_header)
        tap(name + "-title", "Jamie Chen")
        tap(name + "-contact", "Close")
        journey.wait(name + "-returned", check_header)

    rotate("landscape-left")
    if journey.wait("home", lambda entries: any(e.get("label") == "Hide Sidebar" for e in entries)):
        tap("hide", "Hide Sidebar")
    tap("chat", "Chat", "RadioButton")
    tap("list", "Jamie Chen", "StaticText")
    verify_controls("landscape")
    rotate("portrait")
    verify_controls("portrait")
    tap("search", "Search Conversations", "TextField")
    journey.wait("scope", lambda entries: journey.element(entries, "Messages", "RadioButton"))
    print(f"iPad Chat controls passed. Evidence in {args.output}")


if __name__ == "__main__":
    main()
