import XCTest

final class ConversationSwipeUITests: SnapshotUITestCase {
    func testSwipeDeletesOnlyTheSwipedConversation() {
        tap(chatTab)
        let row = conversationRow("Jamie Chen")
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        waitForTransition()
        row.swipeLeft()
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: timeout), "Reveal the native swipe action")
        XCTAssertFalse(app.textViews["Message"].exists, "Swiping must not open the conversation")
        tap(delete)
        XCTAssertTrue(app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout))
        let cancel = app.buttons["Cancel"]
        if cancel.exists {
            tap(cancel)
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.8)).tap()
        }
        XCTAssertTrue(row.exists, "Cancel preserves the conversation")
        row.swipeLeft()
        tap(delete)
        XCTAssertTrue(app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout))
        tap(app.sheets.buttons["Delete"].exists ? app.sheets.buttons["Delete"] : delete)
        XCTAssertTrue(row.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(conversationRow("Alex Morgan").exists)
        XCTAssertTrue(conversationRow("Sam Rivera").exists)
        XCTAssertFalse(app.buttons["Done"].exists)
    }
}
