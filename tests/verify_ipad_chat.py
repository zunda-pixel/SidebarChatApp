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

    def check_tiled(entries, contact):
        journey.element(entries, "Hide Sidebar", "Button")
        sidebar = journey.element(entries, "Chat", "StaticText")
        journey.element(entries, "Select", "Button")
        row = journey.element(entries, "Alex Morgan", "StaticText")
        title = journey.element(entries, contact, "Button")
        composer = journey.element(entries, "Message", "TextArea")
        require(sidebar["x"] + sidebar["width"] <= row["x"],
                "Tile the sidebar beside the list instead of covering it")
        edge = row["x"] + row["width"]
        require(edge <= title["x"] and edge <= composer["x"]
                and composer["x"] + composer["width"] <= journey.screen["width"],
                "Keep the conversation inside the remaining width")
        return row["x"]

    rotate("landscape-left")
    if journey.wait("home", lambda entries: any(e.get("label") == "Toggle sidebar" for e in entries)):
        tap("show", "Toggle sidebar")
    tap("chat", "Chat", "StaticText")
    for name, contact in (("tiled", "Alex Morgan"), ("switched", "Jamie Chen")):
        row = journey.wait(name + "-row", lambda entries: journey.element(entries, contact, "StaticText"))
        journey.tap(row)
        left = journey.wait(name, lambda entries: check_tiled(entries, contact))
        require(abs(row["x"] - left) <= 1, "Keep the sidebar stationary across selection")
    journey.run("screenshot", "--output", str(args.output / "tiled.png"))
    tap("tiled-select", "Select")
    tap("tiled-done", "Done")
    journey.wait("tiled-restored", lambda entries: check_tiled(entries, "Jamie Chen"))
    tap("hide", "Hide Sidebar")
    verify_controls("landscape")
    rotate("portrait")
    verify_controls("portrait")
    rotate("landscape-left")
    tap("reopen", "Toggle sidebar")
    journey.wait("retiled", lambda entries: check_tiled(entries, "Jamie Chen"))
    tap("hide-again", "Hide Sidebar")
    journey.wait("wide-restored", check_header)
    tap("search", "Search Conversations", "TextField")
    journey.wait("scope", lambda entries: journey.element(entries, "Messages", "RadioButton"))
    print(f"iPad Chat controls passed. Evidence in {args.output}")


if __name__ == "__main__":
    main()
