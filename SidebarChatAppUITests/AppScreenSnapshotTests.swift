import XCTest

/// Full-screen snapshots of each screen of the app, to catch unintended visual changes.
///
/// Each test needs one layout: inner portrait with bottom tabs or landscape with the sidebar, and skips
/// in the other. Run them through `tests/ui_snapshots.py`, which rotates the simulator, fixes the
/// status bar at 9:41 and switches the appearance, so the screenshots do not depend on the clock.
final class AppScreenSnapshotTests: SnapshotUITestCase {
    // MARK: - Inner portrait, bottom tabs with split Chat

    func testPortraitHome() throws {
        try requirePortrait()
        assertScreen(named: "home")
    }

    func testPortraitHomeDetail() throws {
        try requirePortrait()
        tap(app.staticTexts["Item 3"])
        XCTAssertTrue(app.navigationBars["Item 3"].waitForExistence(timeout: timeout), "Push Item 3")
        assertScreen(named: "home-detail")
    }

    func testPortraitChatList() throws {
        try requirePortrait()
        tap(chatTab)
        XCTAssertTrue(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        assertScreen(named: "chat-list")
    }

    func testPortraitChatSelection() throws {
        try requirePortrait()
        tap(chatTab)
        tap(app.buttons["Select"])
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: timeout), "Enter selection mode")
        tap(conversationRow("Jamie Chen"))
        tap(conversationRow("Sam Rivera"))
        assertScreen(named: "chat-selection")
    }

    func testPortraitConversation() throws {
        try requirePortrait()
        openConversation("Taylor Reed")
        assertScreen(named: "conversation")
    }

    func testPortraitMeetingPlace() throws {
        try requirePortrait()
        openConversation("Taylor Reed")
        openMeetingPlace()
        assertScreen(named: "meeting-place")
    }

    func testPortraitContact() throws {
        try requirePortrait()
        openConversation("Taylor Reed")
        openContact("Taylor Reed")
        assertScreen(named: "contact")
    }

    // MARK: - Landscape, sidebar

    func testLandscapeHome() throws {
        try requireLandscape()
        assertScreen(named: "home")
    }

    func testLandscapeHomeDetail() throws {
        try requireLandscape()
        tap(app.staticTexts["Item 3"])
        XCTAssertTrue(app.navigationBars["Item 3"].waitForExistence(timeout: timeout), "Push Item 3")
        assertScreen(named: "home-detail")
    }

    func testLandscapeChatList() throws {
        try requireLandscape()
        tap(chatTab)
        XCTAssertTrue(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        assertScreen(named: "chat-list")
    }

    func testLandscapeConversation() throws {
        try requireLandscape()
        openConversation("Taylor Reed")
        // Select's native glass extends beyond its accessibility frame; its visible capsule is 48 pt.
        XCTAssertEqual(app.buttons["Taylor Reed"].frame.height, 48,
                       accuracy: 1, "Match the visible Select capsule without enlarging the inner padding")
        assertScreen(named: "conversation")
    }

    func testLandscapeExpandedConversation() throws {
        try requireLandscape()
        openConversation("Taylor Reed")
        tap(app.buttons["Expand Conversation"])
        XCTAssertTrue(app.buttons["Show Conversations"].waitForExistence(timeout: timeout), "Expand")
        assertScreen(named: "conversation-expanded")
    }

    func testLandscapeTiledSidebar() throws {
        try requireLandscape()
        openConversation("Taylor Reed")
        tap(app.buttons["Toggle sidebar"])
        XCTAssertTrue(app.cells["Home"].waitForExistence(timeout: timeout), "Open the tiled sidebar")
        assertScreen(named: "chat-tiled-sidebar")
    }

    func testLandscapeChatSelection() throws {
        try requireLandscape()
        openConversation("Taylor Reed")
        tap(app.buttons["Select"])
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: timeout), "Enter selection mode")
        tap(conversationRow("Jamie Chen"))
        tap(conversationRow("Sam Rivera"))
        assertScreen(named: "chat-selection")
    }

    func testLandscapeMeetingPlace() throws {
        try requireLandscape()
        openConversation("Taylor Reed")
        openMeetingPlace()
        assertScreen(named: "meeting-place")
    }

    func testLandscapeContact() throws {
        try requireLandscape()
        openConversation("Taylor Reed")
        openContact("Taylor Reed")
        assertScreen(named: "contact")
    }

    // MARK: - Steps

    private func requirePortrait() throws {
        try XCTSkipIf(isLandscape, "Rotate the device to portrait for this layout")
    }

    private func requireLandscape() throws {
        try XCTSkipUnless(isLandscape, "Rotate the device to landscape for this layout")
    }

    /// Scrolls back to the Meeting Place message and opens it.
    private func openMeetingPlace() {
        let button = app.buttons["Open Meeting Place"]
        let messages = app.textViews["Message"]
        for _ in 0..<8 where !(button.exists && button.isHittable) {
            // The message list is flipped: dragging down shows older messages.
            let start = messages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 300)))
        }
        tap(button)
        XCTAssertTrue(app.navigationBars["Meeting Place"].waitForExistence(timeout: timeout), "Open Meeting Place")
    }

    /// Opens the contact from the conversation title capsule.
    private func openContact(_ name: String) {
        tap(app.navigationBars.buttons[name])
        XCTAssertTrue(app.buttons["Call"].waitForExistence(timeout: timeout), "Open \(name)'s contact")
    }

    /// Waits for transitions and scroll indicators to settle, then compares the whole screen.
    private func assertScreen(
        named name: String, file: StaticString = #filePath, testName: String = #function, line: UInt = #line
    ) {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "screen settles")], timeout: 2)
        assertScreenshot(of: app.windows.firstMatch.frame, named: name, file: file, testName: testName, line: line)
    }
}
