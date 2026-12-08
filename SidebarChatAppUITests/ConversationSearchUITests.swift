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
        let listBounds = conversationRow("Alex Morgan").frame
        var search = app.searchFields.firstMatch
        if !search.exists, !app.textFields.firstMatch.exists {
            conversationRow("Alex Morgan").swipeDown()
            try await waitForTransition()
        }
        if !search.exists { search = app.textFields.firstMatch }
        try tap(search)
        try #require(search.wait(for: \.isHittable, toEqual: true, timeout: timeout), "Keep the focused search field visible")
        try #require(search.frame.minX >= listBounds.minX - 1 && search.frame.maxX <= listBounds.maxX + 1,
                     "Keep focused search inside the conversation list")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            try #require(search.frame.maxY <= keyboard.frame.minY + 1, "Keep focused search above the software keyboard")
        }
        search.typeText("zzzznotfound")
        try #require(search.value as? String == "zzzznotfound", "Keep the active search text visible")
        try #require(app.staticTexts["No Results"].waitForExistence(timeout: timeout))
        try #require(app.staticTexts["Check the spelling or try a new search."].exists)
        try #require(!(conversationRow("Alex Morgan").exists))
        Attachment.record(app.screenshot().pngRepresentation, named: "no-results.png")
        Attachment.record(try #require(screenshot().pngData()), named: "no-results-screen.png")
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "zzzznotfound".count))
        try #require(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        try #require(!(app.staticTexts["No Results"].exists))
        search.typeText("Alex")
        try #require(conversationRow("Alex Morgan").exists)
        try #require(!(conversationRow("Jamie Chen").exists))
        try #require(!(app.staticTexts["No Results"].exists))
    }

}
