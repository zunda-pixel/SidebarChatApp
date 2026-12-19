import Foundation
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class InnerDisplayUITests: SnapshotUITestSupport {
    @Test
    func testPortraitConversationPushesFullWidthAndRestoresTabs() async throws {
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        try #require(
            !(isLandscape || min(window.width, window.height) < 600),
            "Open the inner display in portrait"
        )
        try tap(chatTab)
        try #require(app.tabBars.buttons["Chat"].isHittable)
        try #require((conversationRow("Jamie Chen").frame.width) > (window.width * 0.9))
        try tap(conversationRow("Alex Morgan"))
        let composer = app.textViews["Message"]
        try #require(composer.waitForExistence(timeout: timeout))
        try await waitForTransition()
        try #require((composer.frame.minX) < (40))
        try #require((composer.frame.width) > (window.width * 0.85))
        try #require(!(conversationRow("Jamie Chen").isHittable))
        try #require(!(app.tabBars.buttons["Chat"].isHittable))
        try #require(!(app.buttons["Expand Conversation"].exists))
        try tap(app.navigationBars.buttons.element(boundBy: 0))
        try #require(conversationRow("Jamie Chen").waitForExistence(timeout: timeout))
        try await waitForTransition()
        try #require(app.tabBars.buttons["Chat"].isHittable)
    }

    @Test
    func testLandscapePanesReachTheBottomEdge() async throws {
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        try #require(
            isLandscape && min(window.width, window.height) >= 600,
            "Open the inner display in landscape"
        )
        try tap(chatTab)
        let hideSidebar = app.buttons["Hide Sidebar"]
        if hideSidebar.exists {
            try tap(hideSidebar)
            try await waitForTransition()
        }
        let alex = conversationRow("Alex Morgan")
        try #require(alex.waitForExistence(timeout: timeout))
        #expect(
            alex.frame.width > window.width * 0.9,
            "Fill the list column before opening the conversation"
        )
        #expect(!app.textViews["Message"].exists, "Hide the offscreen composer from accessibility")
        // The detail extends behind the vertical toolbar. Sample both the top
        // rim and the placeholder where they would otherwise enter the window.
        let toolbarX = window.maxX - 35
        let toolbarBackground = color(at: CGPoint(x: toolbarX, y: window.maxY - 110))
        for offset in [69.0, 49.0] {
            let sample = color(at: CGPoint(x: toolbarX, y: window.maxY - offset))
            #expect(
                sample.isClose(to: toolbarBackground, tolerance: 4),
                "Keep the unselected composer offscreen"
            )
        }
        try tap(alex)
        try #require(app.textViews["Message"].waitForExistence(timeout: timeout))
        try await waitForTransition()
        let list = app.collectionViews.containing(.staticText, identifier: "Jamie Chen").firstMatch
        #expect(
            abs(list.frame.width - window.width * 0.42) <= 1,
            "Respect the requested split width after opening"
        )
        try #require(
            abs((list.frame.maxY) - (window.maxY)) <= (1),
            "Extend the list behind the home indicator"
        )
        let composer = app.textViews["Message"]
        try #require(
            abs((window.maxY - composer.frame.maxY) - (26.5)) <= (2),
            "Keep the original composer gap without an extra bottom strip"
        )
        let field = app.searchFields.firstMatch
        let search = field.exists ? field : app.textFields.firstMatch
        try #require(search.exists)
        try #require(
            abs((search.frame.midY) - (composer.frame.midY)) <= (3),
            "Keep native search at its original position beside the composer"
        )
    }

}
