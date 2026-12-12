import Foundation
import Testing
import XCUIAutomation

/// The sidebar's visibility across tab changes in landscape.
@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class SidebarUITests: SnapshotUITestSupport {
    /// Choosing Chat in the sidebar for the first time after launch leaves the sidebar open.
    @Test
    func testLandscapeChoosingChatKeepsTheSidebarOpen() async throws {
        defer { app.terminate() }
        try #require(isLandscape, "Rotate the device to landscape for the sidebar")
        // UIKit restores the sidebar's visibility from the previous launch.
        let open = app.buttons["Toggle sidebar"]
        if open.waitForExistence(timeout: 2) {
            open.tap()
        }
        try #require(
            app.buttons["Hide Sidebar"].waitForExistence(timeout: timeout),
            "Open the sidebar on Home"
        )
        try await waitForTransition()

        try tap(app.cells["Chat"])
        try #require(
            conversationRow("Alex Morgan").waitForExistence(timeout: timeout),
            "Show the Chat list"
        )
        try await waitForTransition()

        try #require(app.cells["Home"].exists, "Keep the sidebar open after choosing Chat")
        try #require(app.buttons["Hide Sidebar"].exists, "Keep the sidebar's own button")
        try #require(!(app.buttons["Toggle sidebar"].exists), "Show no button for a closed sidebar")
    }
}
