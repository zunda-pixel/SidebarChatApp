import Foundation
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class ConversationSwipeUITests: SnapshotUITestSupport {
    @Test
    func testSwipeDeletesOnlyTheSwipedConversation() async throws {
        defer { app.terminate() }
        try tap(chatTab)
        let row = conversationRow("Jamie Chen")
        try #require(row.waitForExistence(timeout: timeout))
        try await waitForTransition()
        row.swipeLeft()
        let delete = app.buttons["Delete"]
        try #require(delete.waitForExistence(timeout: timeout), "Reveal the native swipe action")
        try #require(!(app.textViews["Message"].exists), "Swiping must not open the conversation")
        try tap(delete)
        try #require(app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout))
        let cancel = app.buttons["Cancel"]
        if cancel.exists {
            try tap(cancel)
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.8)).tap()
        }
        try #require(row.exists, "Cancel preserves the conversation")
        row.swipeLeft()
        try tap(delete)
        try #require(app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout))
        try tap(app.sheets.buttons["Delete"].exists ? app.sheets.buttons["Delete"] : delete)
        try #require(row.waitForNonExistence(timeout: timeout))
        try #require(conversationRow("Alex Morgan").exists)
        try #require(conversationRow("Sam Rivera").exists)
        try #require(!(app.buttons["Done"].exists))
    }
}
