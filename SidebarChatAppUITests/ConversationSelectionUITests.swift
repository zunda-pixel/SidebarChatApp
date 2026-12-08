import XCTest

final class ConversationSelectionUITests: SnapshotUITestCase {
    func testLandscapeSelectionCountReplacesAndRestoresTheConversation() throws {
        try XCTSkipIf(!isLandscape, "Selection detail uses split Chat")
        openConversation("Alex Morgan")
        tap(app.buttons["Select"])
        XCTAssertTrue(app.staticTexts["0 Conversations Selected"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.textViews["Message"].exists)
        XCTAssertFalse(app.navigationBars.buttons["Alex Morgan"].exists)
        tap(conversationRow("Jamie Chen"))
        XCTAssertTrue(app.staticTexts["1 Conversation Selected"].exists)
        tap(conversationRow("Sam Rivera"))
        XCTAssertTrue(app.staticTexts["2 Conversations Selected"].exists)
        tap(conversationRow("Jamie Chen"))
        XCTAssertTrue(app.staticTexts["1 Conversation Selected"].exists)
        tap(app.buttons["Done"])
        XCTAssertTrue(app.textViews["Message"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.navigationBars.buttons["Alex Morgan"].exists)
        XCTAssertFalse(app.staticTexts["1 Conversation Selected"].exists)
    }

    func testLandscapeSelectionCountWithoutAnOpenConversation() throws {
        try XCTSkipIf(!isLandscape, "Selection detail uses split Chat")
        tap(chatTab)
        waitForTransition()
        tap(app.buttons["Select"])
        XCTAssertTrue(app.staticTexts["0 Conversations Selected"].waitForExistence(timeout: timeout))
        tap(conversationRow("Jamie Chen"))
        XCTAssertTrue(app.staticTexts["1 Conversation Selected"].exists)
        tap(app.buttons["Done"])
        XCTAssertFalse(app.staticTexts["1 Conversation Selected"].exists)
        XCTAssertFalse(app.textViews["Message"].exists)
        XCTAssertTrue(conversationRow("Alex Morgan").isHittable)
    }

    func testLandscapeDeletingTheOpenConversationClosesTheSummaryAndDetail() throws {
        try XCTSkipIf(!isLandscape, "Selection detail uses split Chat")
        openConversation("Alex Morgan")
        tap(app.buttons["Select"])
        tap(conversationRow("Alex Morgan"))
        XCTAssertTrue(app.staticTexts["1 Conversation Selected"].exists)
        tap(app.buttons["Delete Selected Conversations"])
        XCTAssertTrue(app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout))
        tap(app.buttons["Delete"])
        XCTAssertTrue(conversationRow("Alex Morgan").waitForNonExistence(timeout: timeout))
        XCTAssertFalse(app.staticTexts["1 Conversation Selected"].exists)
        XCTAssertFalse(app.textViews["Message"].exists)
        XCTAssertTrue(conversationRow("Jamie Chen").exists)
        XCTAssertTrue(app.buttons["Select"].exists)
    }

}
