#!/usr/bin/env python3
"""Check drafts and message searches across inner Duo layouts from a fresh Home launch."""
import argparse
from pathlib import Path
import time

from verify import CHAT, Journey, require


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--output", type=Path, default=Path("/tmp/sidebar-chat-state"))
    args = parser.parse_args()
    journey = Journey(args.device, args.output, 1)

    def rotate(orientation):
        journey.run("ios", "rotate", orientation)
        time.sleep(journey.settle)

    def capture(name, check):
        result = journey.wait(name, check)
        journey.run("screenshot", "--output", str(args.output / f"{name}.png"))
        return result

    def tap(name, label, role):
        journey.tap(journey.wait(name, lambda entries: journey.element(entries, label, role)))

    def reveal_search(name):
        journey.run("swipe", "180,300", "180,560", "--duration", "0.6")
        time.sleep(journey.settle)
        return journey.wait(name, journey.conversation_search_field)["frame"]

    def check_search(entries, query, preview):
        field = journey.conversation_search_field(entries)
        require(query in (field.get("value"), field.get("label")), f"Preserve the query {query}")
        # A name search cannot produce this row. Check the older matching message
        # even when UIKit has dismissed the segmented control.
        require(any(item["role"] == "StaticText" and item.get("label") == CHAT
                    and item.get("value") == preview for item in entries),
                f"Keep the Messages scope and preview {preview}")
        return field["frame"]

    def composer(entries, name, draft):
        journey.element(entries, name, "Button")
        frame = journey.element(entries, "Message", "TextArea")
        require(any(item["role"] == "TextArea" and item.get("label") == "Message"
                    and (item.get("value") or "") == draft for item in entries),
                f"Expected {name}'s draft to be {draft!r}")
        return frame

    journey.run("ios", "fold", "open")
    rotate("portrait")
    tap("home", "Chat", "RadioButton")
    journey.tap(reveal_search("portrait-search"))
    tap("portrait-scopes", "Messages", "RadioButton")
    journey.run("type", "LEMON CAKE")
    cake = ("LEMON CAKE", "I had the lemon cake last week.")
    capture("portrait-results", lambda entries: check_search(entries, *cake))
    tap("open-alex", CHAT, "StaticText")
    journey.tap(journey.wait("portrait-alex", lambda entries: composer(entries, CHAT, "")))
    journey.run("type", "50391")
    capture("portrait-draft", lambda entries: composer(entries, CHAT, "50391"))

    rotate("landscape-left")

    def split(entries):
        editor = composer(entries, CHAT, "50391")
        field = check_search(entries, *cake)
        require(field["x"] + field["width"] <= editor["x"], "Show the filtered list beside the conversation")
        return field

    # Change both values on the split side so returning to the previous
    # portrait views cannot pass just by showing their stale state.
    journey.tap(capture("landscape-restored", split))
    journey.run("ios", "key-combo", "--modifiers", "227", "--key", "4")
    journey.run("ios", "key", "42")
    journey.run("type", "BOOKSTORE")
    bookstore = ("BOOKSTORE", "Want to stop by the bookstore afterward?")
    capture("landscape-results", lambda entries: check_search(entries, *bookstore))
    tap("open-jamie", "Jamie Chen", "StaticText")
    journey.tap(journey.wait("landscape-jamie", lambda entries: composer(entries, "Jamie Chen", "")))
    journey.run("type", "60942")
    capture("landscape-draft", lambda entries: composer(entries, "Jamie Chen", "60942"))

    rotate("portrait")
    capture("portrait-restored", lambda entries: composer(entries, "Jamie Chen", "60942"))
    tap("portrait-back", "Back", "Button")
    reveal_search("portrait-search-return")
    capture("portrait-results-return", lambda entries: check_search(entries, *bookstore))
    tap("reopen-alex", CHAT, "StaticText")
    capture("portrait-alex-return", lambda entries: composer(entries, CHAT, "50391"))
    print(f"Conversation drafts and message search survived both layout changes. Evidence in {args.output}")


if __name__ == "__main__":
    main()
