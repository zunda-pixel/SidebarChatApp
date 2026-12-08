import Foundation
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class ConversationSearchUITests: SnapshotUITestSupport {
    @Test
    func testNoResultsExplainsHowToSearchAgain() async throws {
        defer { app.terminate() }
        try tap(chatTab)
        try await waitForTransition()
        var search = app.searchFields.firstMatch
        if !search.exists, !app.textFields.firstMatch.exists {
            conversationRow("Alex Morgan").swipeDown()
            try await waitForTransition()
        }
        if !search.exists { search = app.textFields.firstMatch }
        try tap(search)
        search.typeText("zzzznotfound")
        try #require(app.staticTexts["No Results"].waitForExistence(timeout: timeout))
        try #require(app.staticTexts["Check the spelling or try a new search."].exists)
        try #require(!(conversationRow("Alex Morgan").exists))
        Attachment.record(app.screenshot().pngRepresentation, named: "no-results.png")
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "zzzznotfound".count))
        try #require(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        try #require(!(app.staticTexts["No Results"].exists))
        search.typeText("Alex")
        try #require(conversationRow("Alex Morgan").exists)
        try #require(!(conversationRow("Jamie Chen").exists))
        try #require(!(app.staticTexts["No Results"].exists))
    }

}
