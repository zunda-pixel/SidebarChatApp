import XCTest

/// Long-press menus on message bubbles and conversation rows, driven with real touches.
final class ContextMenuUITests: SnapshotUITestCase {
    // MARK: - Message bubbles

    /// The menu opens below a bubble low on the screen, lists Copy above Delete, and lifts the
    /// bubble in its resting color in light appearance and one step lighter in dark appearance.
    func testMessageMenuOpensBelowTheBubble() throws {
        openConversation("Taylor Reed")
        let bubble = element("A guide to walking trails around the city.")
        let resting = color(at: paddingPoint(beside: bubble))

        bubble.press(forDuration: 0.8)
        let copy = app.buttons["Copy"]
        let delete = app.buttons["Delete"]
        XCTAssertTrue(copy.waitForExistence(timeout: timeout), "Show Copy in the bubble menu")
        XCTAssertTrue(delete.exists, "Show Delete in the bubble menu")
        waitForMenuToSettle()

        XCTAssertLessThan(copy.frame.minY, delete.frame.minY, "List Copy above Delete")
        let lifted = bubble.frame
        XCTAssertGreaterThanOrEqual(copy.frame.minY, lifted.maxY - 1, "Open the menu below the bubble")
        let liftedColor = color(at: paddingPoint(beside: bubble))
        if isDark {
            XCTAssertTrue(
                liftedColor.isLighter(than: resting, by: 8),
                "Lighten the lifted bubble in dark appearance, got \(liftedColor) from \(resting)"
            )
        } else {
            XCTAssertTrue(
                resting.isClose(to: liftedColor, tolerance: 8),
                "Keep the lifted bubble's resting color, got \(liftedColor) from \(resting)"
            )
        }
        // The lifted copy of the bubble can sit a few points off its label, so keep the full width.
        let band = lifted.union(delete.frame).insetBy(dx: 0, dy: -24)
        let width = app.windows.firstMatch.frame.width
        assertScreenshot(of: CGRect(x: 0, y: band.minY, width: width, height: band.height), named: "message-menu")
    }

    /// Copy places the bubble text on the pasteboard, checked by pasting it into the composer.
    func testCopyPutsTheBubbleTextOnThePasteboard() throws {
        let text = "Will do. See you Saturday!"
        openConversation("Taylor Reed")
        element(text).press(forDuration: 0.8)
        tap(app.buttons["Copy"])

        let composer = app.textViews["Message"]
        tap(composer)
        // Holding the focused, empty composer shows the edit menu.
        composer.press(forDuration: 1)
        let menuItem = app.menuItems["Paste"]
        tap(menuItem.waitForExistence(timeout: 2) ? menuItem : app.buttons["Paste"])
        XCTAssertEqual(composer.value as? String, text, "Paste the copied bubble text")
    }

    /// Delete removes the latest bubble, closes the gap above the composer and updates the
    /// conversation row's preview.
    func testDeleteRemovesTheBubbleAndUpdatesThePreview() throws {
        let latest = "See you at two!"
        let previous = "Will do. See you Saturday!"
        openConversation("Taylor Reed")
        element(latest).press(forDuration: 0.8)
        tap(app.buttons["Delete"])

        XCTAssertTrue(
            app.staticTexts.matching(
                NSPredicate(format: "label == %@ AND value == 'Sent'", latest)
            ).firstMatch.waitForNonExistence(timeout: timeout),
            "Remove the deleted bubble"
        )
        let remaining = element(previous)
        let composer = app.textViews["Message"]
        let gap = composer.frame.minY - remaining.frame.maxY
        XCTAssertTrue((0...60).contains(gap), "Close the gap above the composer, got \(gap) pt")

        // With bottom tabs the conversation covers the list.
        let back = app.navigationBars.buttons["Back"]
        if back.exists { back.tap() }
        let row = conversationRow("Taylor Reed")
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        XCTAssertEqual(row.value as? String, previous, "Show the remaining latest message in the row")
    }

    // MARK: - Conversation rows

    /// Delete in a row's menu confirms in a dialog and removes only that conversation, without
    /// entering selection mode.
    func testRowMenuDeletesOnlyThatConversation() throws {
        tap(chatTab)
        let row = conversationRow("Jamie Chen")
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        waitForTransition()
        row.press(forDuration: 0.8)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: timeout), "Show Delete in the row menu")
        waitForMenuToSettle()
        assertScreenshot(of: row.frame.union(delete.frame).insetBy(dx: -12, dy: -12), named: "row-menu")
        delete.tap()

        XCTAssertTrue(
            app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout),
            "Confirm the deletion in a dialog"
        )
        // An action sheet with bottom tabs, a popover anchored to the row with the sidebar.
        let confirm = app.sheets.buttons["Delete"].exists ? app.sheets.buttons["Delete"] : app.buttons["Delete"]
        tap(confirm)

        XCTAssertTrue(row.waitForNonExistence(timeout: timeout), "Remove the deleted conversation")
        XCTAssertTrue(conversationRow("Sam Rivera").exists, "Keep the other conversations")
        XCTAssertFalse(app.buttons["Done"].exists, "Stay out of selection mode")
    }
}
