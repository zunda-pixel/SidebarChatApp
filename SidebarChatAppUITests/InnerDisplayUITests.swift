import XCTest

final class InnerDisplayUITests: SnapshotUITestCase {
    func testPortraitConversationPushesFullWidthAndRestoresTabs() throws {
        let window = app.windows.firstMatch.frame
        try XCTSkipIf(isLandscape || min(window.width, window.height) < 600, "Open the inner display in portrait")
        tap(chatTab)
        XCTAssertTrue(app.tabBars.buttons["Chat"].isHittable)
        XCTAssertGreaterThan(conversationRow("Jamie Chen").frame.width, window.width * 0.9)
        tap(conversationRow("Alex Morgan"))
        let composer = app.textViews["Message"]
        XCTAssertTrue(composer.waitForExistence(timeout: timeout))
        waitForTransition()
        XCTAssertLessThan(composer.frame.minX, 40)
        XCTAssertGreaterThan(composer.frame.width, window.width * 0.85)
        XCTAssertFalse(conversationRow("Jamie Chen").isHittable)
        XCTAssertFalse(app.tabBars.buttons["Chat"].isHittable)
        XCTAssertFalse(app.buttons["Expand Conversation"].exists)
        tap(app.navigationBars.buttons.element(boundBy: 0))
        XCTAssertTrue(conversationRow("Jamie Chen").waitForExistence(timeout: timeout))
        waitForTransition()
        XCTAssertTrue(app.tabBars.buttons["Chat"].isHittable)
    }

    func testLandscapePanesReachTheBottomEdge() throws {
        let window = app.windows.firstMatch.frame
        try XCTSkipIf(!isLandscape || min(window.width, window.height) < 600, "Open the inner display in landscape")
        openConversation("Alex Morgan")
        let list = app.collectionViews.containing(.staticText, identifier: "Jamie Chen").firstMatch
        XCTAssertEqual(list.frame.maxY, window.maxY, accuracy: 1, "Extend the list behind the home indicator")
        let composer = app.textViews["Message"]
        XCTAssertEqual(window.maxY - composer.frame.maxY, 26.5, accuracy: 2, "Keep the original composer gap without an extra bottom strip")
        let field = app.searchFields.firstMatch
        let search = field.exists ? field : app.textFields.firstMatch
        XCTAssertTrue(search.exists)
        XCTAssertEqual(search.frame.midY, composer.frame.midY, accuracy: 3, "Keep native search at its original position beside the composer")
    }

}
