#!/usr/bin/env python3
"""Check Chat from a fresh Home launch on an 11-inch iPad Pro, full screen."""
import argparse
from pathlib import Path
import time

from verify import Journey, center_y, require


def check_column_height(entries, screen, *, contact=False):
    # The list can slide away for the inspector. The message pane and its
    # neighbor must still fill the window behind the status bar.
    columns = [item for item in entries if item["role"] == "Group"
               and item["frame"]["height"] > screen["height"] / 2]
    require(len(columns) >= 2, "Expected split Chat columns")
    if contact:
        require(any(item.get("uniqueId") == "Contact details" for item in columns),
                "Expected the contact inspector beside the conversation")
    for item in columns:
        frame = item["frame"]
        require(abs(frame["y"]) <= 1 and abs(frame["height"] - screen["height"]) <= 1,
                f"Extend each column to the screen edges, including the status bar: {frame}")


def sidebar_control(entries, *, opened):
    require(not any(item.get("role") == "RadioButton" and item.get("label") in ("Home", "Chat")
                    for item in entries), "Keep Home and Chat in the sidebar only")
    buttons = [item for item in entries if item.get("role") == "Button"
               and item.get("label") in ("Hide Sidebar", "Toggle sidebar")]
    require(len(buttons) == 1, "Show exactly one sidebar control")
    if opened:
        for name in ("Home", "Chat"):
            Journey.element(entries, name, "StaticText")
    toggle = Journey.element(entries, "Hide Sidebar" if opened else "Toggle sidebar", "Button")
    if not opened:
        require(toggle["x"] < 32, "Put the sidebar toggle at the leading edge")
    return toggle


def check_chat_header(entries, *, opened, contact=None):
    toggle = sidebar_control(entries, opened=opened)
    heading = Journey.element(entries, "Conversations", "Heading")
    select = Journey.element(entries, "Select", "Button")
    require(toggle["x"] + toggle["width"] <= heading["x"], "Keep the heading clear of the toggle")
    controls = [heading, select]
    if contact:
        controls.append(Journey.element(entries, contact, "Button"))
    for frame in controls:
        require(abs(center_y(frame) - center_y(toggle)) <= 2,
                f"Align the Chat headers with the sidebar control: {frame} vs {toggle}")
    search = Journey.element(entries, "Search Conversations", "TextField")
    require(heading["x"] + heading["width"] <= select["x"]
            and select["y"] + select["height"] <= search["y"],
            "Keep Select beside the heading and search below it")


def check_contact_layout(entries, screen, *, expanded=False):
    check_column_height(entries, screen, contact=True)
    title = Journey.element(entries, "Jamie Chen", "Button")
    composer = Journey.element(entries, "Message", "TextArea")
    inspector = next(item["frame"] for item in entries if item.get("uniqueId") == "Contact details")
    if expanded or screen["height"] > screen["width"]:
        require(not any(item.get("label") in ("Conversations", "Search Conversations", "Select")
                        for item in entries), "Hide the conversation list beside the contact")
        leading = 0
    else:
        sidebar_control(entries, opened=False)
        row = Journey.element(entries, "Alex Morgan", "StaticText")
        require(abs(row["x"]) <= 1, "Keep the list at the leading edge without the Home/Chat sidebar")
        leading = row["x"] + row["width"]
    require(leading <= title["x"] <= leading + 32
            and leading <= composer["x"] <= leading + 48
            and 0 <= inspector["x"] - composer["x"] - composer["width"] <= 48,
            "Use the space beside the contact for the selected conversation")
    return Journey.element(entries, "Close", "Button")


def check_sidebar_dismissed_contact(entries):
    require(not any(item.get("uniqueId") == "Contact details" or item.get("label") == "Close"
                    for item in entries), "Opening the landscape sidebar must dismiss contact details")
    Journey.element(entries, "Expand Conversation", "Button")


def verify_contact_divider(journey):
    def widths(entries):
        check_contact_layout(entries, journey.screen)
        row = journey.element(entries, "Alex Morgan", "StaticText")
        composer = journey.element(entries, "Message", "TextArea")
        inspector = next(item["frame"] for item in entries if item.get("uniqueId") == "Contact details")
        return row["width"], composer["width"], inspector

    original, composer, inspector = journey.wait("contact-before-drag", widths)
    # Drag toward the minimum unless that would cross the 280 pt limit.
    target = original - 120 if original - 120 >= 280 else original + 120
    y = journey.screen["height"] / 2
    for name, start, end in (("drag", original, target), ("restore", target, original)):
        journey.run("swipe", f"{start},{y}", f"{end},{y}", "--duration", "0.6")

        def check_drag(entries):
            current, remaining, contact = widths(entries)
            require(abs(current - end) <= 1, f"Move the list divider to {end} pt, got {current}")
            require(abs((remaining - composer) - (original - current)) <= 1,
                    "Give the conversation the space left by the list")
            require(all(abs(contact[key] - inspector[key]) <= 1 for key in ("x", "width")),
                    "Keep contact details in place while dragging")

        journey.wait("contact-divider-" + name, check_drag)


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
        check_chat_header(entries, opened=False, contact="Jamie Chen")
        check_column_height(entries, journey.screen)
        title = journey.element(entries, "Jamie Chen", "Button")
        heading = journey.element(entries, "Conversations", "Heading")
        select = journey.element(entries, "Select", "Button")
        search = journey.conversation_search_field(entries)["frame"]
        row = journey.element(entries, "Alex Morgan", "StaticText")
        require(heading["x"] + heading["width"] <= select["x"]
                and select["x"] + select["width"] <= row["x"] + row["width"] <= title["x"],
                "Keep Select and the contact button on their own sides of the divider")
        require(select["y"] + select["height"] <= search["y"]
                and search["y"] + search["height"] <= row["y"] + 1
                and row["x"] <= search["x"] < search["x"] + search["width"] <= row["x"] + row["width"],
                "Keep search between the header and the first row")
        return select

    def verify_contact(name, *, expanded=False):
        tap(name + "-title", "Jamie Chen")

        def contact_close(entries):
            return check_contact_layout(entries, journey.screen, expanded=expanded)

        close = journey.wait(name + "-contact", contact_close)
        journey.run("screenshot", "--output", str(args.output / f"{name}-contact.png"))
        if name == "landscape":
            verify_contact_divider(journey)
        if name == "portrait":
            rotate("landscape-left")
            journey.wait("contact-rotated-landscape", contact_close)
            rotate("portrait")
            close = journey.wait("contact-rotated-portrait", contact_close)
        journey.tap(close)

    def verify_controls(name):
        select = journey.wait(name, check_header)
        journey.run("screenshot", "--output", str(args.output / f"{name}.png"))
        journey.tap(select)
        tap(name + "-done", "Done")
        journey.wait(name + "-restored", check_header)
        verify_contact(name)
        journey.wait(name + "-returned", check_header)

    def check_tiled(entries, contact):
        check_chat_header(entries, opened=True, contact=contact)
        check_column_height(entries, journey.screen)
        sidebar = journey.element(entries, "Chat", "StaticText")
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
    if journey.wait("home", lambda entries: any(e.get("label") == "Hide Sidebar" for e in entries)):
        tap("hide-home", "Hide Sidebar")
    journey.tap(journey.wait("home-closed", lambda entries: sidebar_control(entries, opened=False)))
    journey.wait("home-open", lambda entries: sidebar_control(entries, opened=True))
    tap("chat", "Chat", "StaticText")
    journey.wait("tiled-list", lambda entries: check_chat_header(entries, opened=True))
    for name, contact in (("tiled", "Alex Morgan"), ("switched", "Jamie Chen")):
        row = journey.wait(name + "-row", lambda entries: journey.element(entries, contact, "StaticText"))
        journey.tap(row)
        left = journey.wait(name, lambda entries: check_tiled(entries, contact))
        require(abs(row["x"] - left) <= 1, "Keep the sidebar stationary across selection")
    journey.run("screenshot", "--output", str(args.output / "tiled.png"))
    tap("tiled-select", "Select")
    tap("tiled-done", "Done")
    journey.wait("tiled-restored", lambda entries: check_tiled(entries, "Jamie Chen"))
    verify_contact("tiled")
    journey.wait("tiled-after-contact", lambda entries: check_tiled(entries, "Jamie Chen"))
    tap("tiled-expand", "Expand Conversation")
    verify_contact("expanded", expanded=True)
    journey.wait("expanded-after-contact", lambda entries: sidebar_control(entries, opened=True))
    tap("tiled-collapse", "Show Conversations")
    journey.wait("tiled-after-collapse", lambda entries: check_tiled(entries, "Jamie Chen"))
    tap("hide", "Hide Sidebar")
    verify_controls("landscape")
    rotate("portrait")
    verify_controls("portrait")

    def portrait_list(entries):
        check_chat_header(entries, opened=True)
        require(not any(e["role"] == "Button" and e.get("label") in ("Jamie Chen", "Expand Conversation")
                        or e["role"] == "TextArea" and e.get("label") == "Message" for e in entries),
                "Clear the active conversation when opening the portrait sidebar")
        sidebar = journey.element(entries, "Chat", "StaticText")
        search = journey.element(entries, "Search Conversations", "TextField")
        row = journey.element(entries, "Jamie Chen", "StaticText")
        require(sidebar["x"] + sidebar["width"] <= row["x"] <= search["x"],
                "Keep the list and search beside the portrait sidebar")
        require(abs(row["x"] + row["width"] - journey.screen["width"]) <= 1,
                "Fill the remaining portrait width with the list")
        return row

    tap("portrait-open", "Toggle sidebar")
    journey.wait("portrait-deselected", portrait_list)
    journey.run("screenshot", "--output", str(args.output / "portrait-deselected.png"))
    tap("portrait-list-hide", "Hide Sidebar")
    journey.wait("portrait-list-closed", lambda entries: journey.list_only(entries, sidebar=False))
    tap("portrait-list-open", "Toggle sidebar")
    row = journey.wait("portrait-list", portrait_list)
    journey.run("screenshot", "--output", str(args.output / "portrait-list.png"))
    journey.tap(row)
    journey.wait("portrait-selected", check_header)

    tap("portrait-multi", "Select")
    tap("portrait-check", "Alex Morgan", "StaticText")
    tap("portrait-multi-sidebar", "Toggle sidebar")

    def checked_with_sidebar(entries):
        sidebar_control(entries, opened=True)
        trash = next((e for e in entries if e.get("label") == "Delete Selected Conversations"), None)
        require(trash and trash.get("value") == "1 conversation selected",
                "Keep the checked row while clearing the underlying conversation")
        return journey.element(entries, "Done", "Button")

    journey.tap(journey.wait("portrait-checked", checked_with_sidebar))
    journey.tap(journey.wait("portrait-after-done", portrait_list))
    journey.wait("portrait-reselected", check_header)
    rotate("landscape-left")
    tap("open-contact-before-sidebar", "Jamie Chen")
    journey.wait("contact-before-sidebar", lambda entries: check_contact_layout(entries, journey.screen))
    tap("reopen", "Toggle sidebar")

    def check_retiled(entries):
        check_sidebar_dismissed_contact(entries)
        return check_tiled(entries, "Jamie Chen")

    journey.wait("retiled", check_retiled)
    journey.run("screenshot", "--output", str(args.output / "retiled.png"))
    tap("return-home", "Home", "StaticText")
    journey.wait("home-list", lambda entries: journey.element(entries, "Item 1", "StaticText"))
    tap("return-chat", "Chat", "StaticText")
    journey.wait("returned-chat", lambda entries: check_tiled(entries, "Jamie Chen"))
    tap("landscape-home", "Home", "StaticText")
    journey.wait("landscape-home-list", lambda entries: journey.element(entries, "Item 1", "StaticText"))
    rotate("portrait")
    if journey.wait("portrait-home", lambda entries: any(e.get("label") == "Toggle sidebar" for e in entries)):
        tap("portrait-home-open", "Toggle sidebar")
    tap("portrait-return-chat", "Chat", "StaticText")
    journey.tap(journey.wait("portrait-after-home", portrait_list))
    journey.wait("portrait-after-home-selected", check_header)
    rotate("landscape-left")
    tap("open-again", "Toggle sidebar")
    journey.wait("tiled-again", lambda entries: check_tiled(entries, "Jamie Chen"))
    tap("hide-again", "Hide Sidebar")
    journey.wait("wide-restored", check_header)
    tap("search", "Search Conversations", "TextField")
    journey.wait("scope", lambda entries: journey.element(entries, "Messages", "RadioButton"))
    print(f"iPad Chat controls passed. Evidence in {args.output}")


if __name__ == "__main__":
    main()
