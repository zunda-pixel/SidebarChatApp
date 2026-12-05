import XCTest

/// The sidebar's visibility across tab changes in landscape.
final class SidebarUITests: SnapshotUITestCase {
    /// Choosing Chat in the sidebar for the first time after launch leaves the sidebar open.
    func testLandscapeChoosingChatKeepsTheSidebarOpen() throws {
        try XCTSkipUnless(isLandscape, "Rotate the device to landscape for the sidebar")
        // UIKit restores the sidebar's visibility from the previous launch.
        let open = app.buttons["Toggle sidebar"]
        if open.waitForExistence(timeout: 2) {
            open.tap()
        }
        XCTAssertTrue(app.buttons["Hide Sidebar"].waitForExistence(timeout: timeout), "Open the sidebar on Home")
        waitForTransition()

        tap(app.cells["Chat"])
        XCTAssertTrue(conversationRow("Alex Morgan").waitForExistence(timeout: timeout), "Show the Chat list")
        waitForTransition()

        XCTAssertTrue(app.cells["Home"].exists, "Keep the sidebar open after choosing Chat")
        XCTAssertTrue(app.buttons["Hide Sidebar"].exists, "Keep the sidebar's own button")
        XCTAssertFalse(app.buttons["Toggle sidebar"].exists, "Show no button for a closed sidebar")
    }
}
