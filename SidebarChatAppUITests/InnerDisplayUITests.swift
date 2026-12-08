import XCTest

/// Run on the open Duo in portrait with tests/ui_snapshots.py.
final class InnerDisplayUITests: SnapshotUITestCase {
    func testPortraitListControlsAvoidTheStatusRegion() throws {
        try requireInnerPortrait()
        tap(chatTab)
        waitForTransition()
        XCTAssertLessThan(conversationRow("Jamie Chen").frame.width, app.windows.firstMatch.frame.width)
        tap(app.buttons["Select"])
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: timeout))
        tap(app.buttons["Done"])
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: timeout))
        waitForTransition()
        let field = app.searchFields.firstMatch
        let search = field.exists ? field : app.textFields.firstMatch
        tap(search)
        search.typeText("Alex")
        clearSearch(search)
    }

    func testPortraitConversationUsesTwoColumns() throws {
        try requireInnerPortrait()
        openConversation("Alex Morgan")
        let list = app.staticTexts["Conversations"].firstMatch
        let title = app.navigationBars.buttons["Alex Morgan"]
        let composer = app.textViews["Message"]
        XCTAssertTrue(list.exists, "Keep the conversation list beside the conversation")
        XCTAssertTrue(conversationRow("Jamie Chen").isHittable)
        XCTAssertLessThan(list.frame.maxX, title.frame.minX)
        XCTAssertGreaterThan(composer.frame.minX, 0)
        XCTAssertTrue(app.tabBars.buttons["Chat"].isHittable, "Keep bottom tabs with the split conversation")
        XCTAssertLessThan(composer.frame.maxY, app.tabBars.firstMatch.frame.minY, "Keep the composer above the tabs")
        XCTAssertFalse(app.buttons["Back"].exists)

        tap(app.buttons["Expand Conversation"])
        waitForTransition()
        tap(app.buttons["Show Conversations"])
        waitForTransition()
        XCTAssertTrue(conversationRow("Jamie Chen").isHittable)
        tap(title)
        XCTAssertTrue(app.buttons["Call"].waitForExistence(timeout: timeout))
        waitForTransition()
        tap(title)
        waitForTransition()
        let field = app.searchFields.firstMatch
        let search = field.exists ? field : app.textFields.firstMatch
        tap(search)
        search.typeText("Alex")
        XCTAssertGreaterThanOrEqual(search.frame.minX, 0)
        XCTAssertLessThanOrEqual(search.frame.maxX, app.windows.firstMatch.frame.maxX)
        clearSearch(search)
    }

    private func requireInnerPortrait() throws {
        let frame = app.windows.firstMatch.frame
        try XCTSkipIf(isLandscape || min(frame.width, frame.height) < 600, "Open the inner display in portrait")
    }

    private func clearSearch(_ search: XCUIElement) {
        // UIKit can retain the clear button's old AX frame while moving search above the keyboard.
        // Tap the visible trailing control using the search field's current frame.
        let trailing = search.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
        trailing.withOffset(CGVector(dx: -24, dy: 0)).tap()
        XCTAssertTrue(conversationRow("Jamie Chen").waitForExistence(timeout: timeout), "Clearing restores the list")
        XCTAssertEqual(search.value as? String, "Search")
    }

}
