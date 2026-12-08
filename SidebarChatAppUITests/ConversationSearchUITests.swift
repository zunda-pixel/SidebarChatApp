import XCTest

final class ConversationSearchUITests: SnapshotUITestCase {
    func testNoResultsExplainsHowToSearchAgain() {
        tap(chatTab)
        waitForTransition()
        var search = app.searchFields.firstMatch
        if !search.exists, !app.textFields.firstMatch.exists {
            conversationRow("Alex Morgan").swipeDown()
            waitForTransition()
        }
        if !search.exists { search = app.textFields.firstMatch }
        tap(search)
        search.typeText("zzzznotfound")
        XCTAssertTrue(app.staticTexts["No Results"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["Check the spelling or try a new search."].exists)
        XCTAssertFalse(conversationRow("Alex Morgan").exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "no-results"
        capture.lifetime = .keepAlways
        add(capture)
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "zzzznotfound".count))
        XCTAssertTrue(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        XCTAssertFalse(app.staticTexts["No Results"].exists)
        search.typeText("Alex")
        XCTAssertTrue(conversationRow("Alex Morgan").exists)
        XCTAssertFalse(conversationRow("Jamie Chen").exists)
        XCTAssertFalse(app.staticTexts["No Results"].exists)
    }

}
