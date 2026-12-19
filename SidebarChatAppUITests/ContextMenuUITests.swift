import Foundation
import Testing
import XCUIAutomation

/// Long-press menus on message bubbles and conversation rows, driven with real touches.
@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class ContextMenuUITests: SnapshotUITestSupport {
    // MARK: - Message bubbles

    /// The menu opens below a bubble low on the screen, lists Copy above Delete, and lifts the
    /// bubble in its resting color in light appearance and one step lighter in dark appearance.
    @Test
    func testMessageMenuOpensBelowTheBubble() async throws {
        defer { app.terminate() }
        try await openConversation("Taylor Reed")
        let bubble = try element("A guide to walking trails around the city.")
        let resting = color(at: paddingPoint(beside: bubble))

        bubble.press(forDuration: 0.8)
        let copy = app.buttons["Copy"]
        let delete = app.buttons["Delete"]
        try #require(copy.waitForExistence(timeout: timeout), "Show Copy in the bubble menu")
        try #require(delete.exists, "Show Delete in the bubble menu")
        try await waitForMenuToSettle()

        try #require((copy.frame.minY) < (delete.frame.minY), "List Copy above Delete")
        let lifted = bubble.frame
        try #require((copy.frame.minY) >= (lifted.maxY - 1), "Open the menu below the bubble")
        let liftedColor = color(at: paddingPoint(beside: bubble))
        if isDark {
            try #require(
                liftedColor.isLighter(than: resting, by: 8),
                "Lighten the lifted bubble in dark appearance, got \(liftedColor) from \(resting)"
            )
        } else {
            try #require(
                resting.isClose(to: liftedColor, tolerance: 8),
                "Keep the lifted bubble's resting color, got \(liftedColor) from \(resting)"
            )
        }
        // The lifted copy of the bubble can sit a few points off its label, so keep the full width.
        let band = lifted.union(delete.frame).insetBy(dx: 0, dy: -24)
        let width = app.windows.firstMatch.frame.width
        try assertScreenshot(
            of: CGRect(x: 0, y: band.minY, width: width, height: band.height),
            named: "message-menu"
        )
    }

    /// Copy places the bubble text on the pasteboard, checked by pasting it into the composer.
    @Test
    func testCopyPutsTheBubbleTextOnThePasteboard() async throws {
        defer { app.terminate() }
        let text = "Will do. See you Saturday!"
        try await openConversation("Taylor Reed")
        try element(text).press(forDuration: 0.8)
        try tap(app.buttons["Copy"])

        let composer = app.textViews["Message"]
        try tap(composer)
        // Holding the focused, empty composer shows the edit menu.
        composer.press(forDuration: 1)
        let menuItem = app.menuItems["Paste"]
        try tap(menuItem.waitForExistence(timeout: 2) ? menuItem : app.buttons["Paste"])
        try #require((composer.value as? String) == (text), "Paste the copied bubble text")
    }

    /// Delete removes the latest bubble, closes the gap above the composer and updates the
    /// conversation row's preview.
    @Test
    func testDeleteRemovesTheBubbleAndUpdatesThePreview() async throws {
        defer { app.terminate() }
        let latest = "See you at two!"
        let previous = "Will do. See you Saturday!"
        try await openConversation("Taylor Reed")
        try element(latest).press(forDuration: 0.8)
        try tap(app.buttons["Delete"])

        try #require(
            app.staticTexts.matching(
                NSPredicate(format: "label == %@ AND value == 'Sent'", latest)
            ).firstMatch.waitForNonExistence(timeout: timeout),
            "Remove the deleted bubble"
        )
        let remaining = try element(previous)
        let composer = app.textViews["Message"]
        let gap = composer.frame.minY - remaining.frame.maxY
        try #require((0...60).contains(gap), "Close the gap above the composer, got \(gap) pt")

        // With bottom tabs the conversation covers the list.
        let back = app.navigationBars.buttons["Back"]
        if back.exists { back.tap() }
        let row = conversationRow("Taylor Reed")
        try #require(row.waitForExistence(timeout: timeout))
        try #require(
            (row.value as? String) == (previous),
            "Show the remaining latest message in the row"
        )
    }

    // MARK: - Conversation rows

    /// Delete in a row's menu confirms in a dialog and removes only that conversation, without
    /// entering selection mode.
    @Test
    func testRowMenuDeletesOnlyThatConversation() async throws {
        defer { app.terminate() }
        try tap(chatTab)
        let row = conversationRow("Jamie Chen")
        try #require(row.waitForExistence(timeout: timeout))
        try await waitForTransition()
        row.press(forDuration: 0.8)
        let delete = app.buttons["Delete"]
        try #require(delete.waitForExistence(timeout: timeout), "Show Delete in the row menu")
        try await waitForMenuToSettle()
        try assertScreenshot(
            of: row.frame.union(delete.frame).insetBy(dx: -12, dy: -12),
            named: "row-menu"
        )
        delete.tap()

        try #require(
            app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout),
            "Confirm the deletion in a dialog"
        )
        // An action sheet with bottom tabs, a popover anchored to the row with the sidebar.
        let confirm = app.sheets.buttons["Delete"].exists
            ? app.sheets.buttons["Delete"]
            : app.buttons["Delete"]
        try tap(confirm)

        try #require(row.waitForNonExistence(timeout: timeout), "Remove the deleted conversation")
        try #require(conversationRow("Sam Rivera").exists, "Keep the other conversations")
        try #require(!(app.buttons["Done"].exists), "Stay out of selection mode")
    }
}
