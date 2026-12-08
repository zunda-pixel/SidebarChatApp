import Foundation
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class ConversationSelectionUITests: SnapshotUITestSupport {
    @Test
    func testLandscapeSelectionCountReplacesAndRestoresTheConversation() async throws {
        defer { app.terminate() }
        try #require(isLandscape, "Selection detail uses split Chat")
        try await openConversation("Alex Morgan")
        try tap(app.buttons["Select"])
        try #require(app.staticTexts["0 Conversations Selected"].waitForExistence(timeout: timeout))
        try #require(!app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(app.buttons["Delete Selected Conversations"].value as? String == "0 conversations selected")
        try #require(!(app.textViews["Message"].exists))
        try #require(!(app.navigationBars.buttons["Alex Morgan"].exists))
        try tap(conversationRow("Jamie Chen"))
        try #require(app.staticTexts["1 Conversation Selected"].exists)
        try #require(app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(app.buttons["Delete Selected Conversations"].value as? String == "1 conversation selected")
        try tap(conversationRow("Sam Rivera"))
        try #require(app.staticTexts["2 Conversations Selected"].exists)
        try #require(app.buttons["Delete Selected Conversations"].value as? String == "2 conversations selected")
        try tap(conversationRow("Jamie Chen"))
        try #require(app.staticTexts["1 Conversation Selected"].exists)
        try #require(app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(app.buttons["Delete Selected Conversations"].value as? String == "1 conversation selected")
        try tap(conversationRow("Sam Rivera"))
        try #require(app.staticTexts["0 Conversations Selected"].exists)
        try #require(!app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(app.buttons["Delete Selected Conversations"].value as? String == "0 conversations selected")
        try tap(app.buttons["Done"])
        try #require(app.textViews["Message"].waitForExistence(timeout: timeout))
        try #require(app.navigationBars.buttons["Alex Morgan"].exists)
        try #require(!(app.staticTexts["1 Conversation Selected"].exists))
    }

    @Test
    func testLandscapeSelectionCountWithoutAnOpenConversation() async throws {
        defer { app.terminate() }
        try #require(isLandscape, "Selection detail uses split Chat")
        try tap(chatTab)
        try await waitForTransition()
        try tap(app.buttons["Select"])
        try #require(app.staticTexts["0 Conversations Selected"].waitForExistence(timeout: timeout))
        try #require(!app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(app.buttons["Delete Selected Conversations"].value as? String == "0 conversations selected")
        try tap(conversationRow("Jamie Chen"))
        try #require(app.staticTexts["1 Conversation Selected"].exists)
        try #require(app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(app.buttons["Delete Selected Conversations"].value as? String == "1 conversation selected")
        try tap(app.buttons["Done"])
        try #require(!(app.staticTexts["1 Conversation Selected"].exists))
        try #require(!(app.textViews["Message"].exists))
        try #require(conversationRow("Alex Morgan").isHittable)
    }

    @Test
    func testLandscapeDeletingTheOpenConversationClosesTheSummaryAndDetail() async throws {
        defer { app.terminate() }
        try #require(isLandscape, "Selection detail uses split Chat")
        try await openConversation("Alex Morgan")
        try tap(app.buttons["Select"])
        try tap(conversationRow("Alex Morgan"))
        try #require(app.staticTexts["1 Conversation Selected"].exists)
        try #require(app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(app.buttons["Delete Selected Conversations"].value as? String == "1 conversation selected")
        try tap(app.buttons["Delete Selected Conversations"])
        try #require(app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout))
        try tap(app.buttons["Delete"])
        try #require(conversationRow("Alex Morgan").waitForNonExistence(timeout: timeout))
        try #require(!(app.staticTexts["1 Conversation Selected"].exists))
        try #require(!(app.textViews["Message"].exists))
        try #require(conversationRow("Jamie Chen").exists)
        try #require(app.buttons["Select"].exists)
    }

}
