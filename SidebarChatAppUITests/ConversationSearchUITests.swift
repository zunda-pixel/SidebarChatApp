import UIKit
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
        try #require(!app.buttons["Messages"].exists, "Show search scopes only during search")
        try tap(search)
        try #require(
            search.wait(for: \.isHittable, toEqual: true, timeout: timeout),
            "Keep the focused search field visible"
        )
        try #require(
            search.frame.minX >= listBounds.minX - 1 && search.frame.maxX <= listBounds.maxX + 1,
            "Keep focused search inside the conversation list"
        )
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            try #require(
                search.frame.maxY <= topOfSoftwareKeyboard(keyboard) + 1,
                "Keep focused search above the software keyboard"
            )
        }
        search.typeText("zzzznotfound")
        try #require(
            search.value as? String == "zzzznotfound",
            "Keep the active search text visible"
        )
        try #require(app.staticTexts["No Results"].waitForExistence(timeout: timeout))
        try #require(app.staticTexts["Check the spelling or try a new search."].exists)
        try #require(!(conversationRow("Alex Morgan").exists))
        Attachment.record(app.screenshot().pngRepresentation, named: "no-results.png")
        Attachment.record(try #require(screenshot().pngData()), named: "no-results-screen.png")
        search.typeText(String(
            repeating: XCUIKeyboardKey.delete.rawValue,
            count: "zzzznotfound".count
        ))
        try #require(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        try #require(!(app.staticTexts["No Results"].exists))
        search.typeText("Alex")
        try #require(conversationRow("Alex Morgan").exists)
        try #require(!(conversationRow("Jamie Chen").exists))
        try #require(!(app.staticTexts["No Results"].exists))
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Alex".count))
        try checkSearchScopes(in: search)
    }

    @Test
    func testLandscapeCloseSearchWithTiledSidebar() async throws {
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        guard isLandscape, min(window.width, window.height) >= 600 else { return }
        app.terminate()
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName",
            UIContentSizeCategory.extraSmall.rawValue
        ]
        app.launch()
        try await openConversation("Taylor Reed")
        try tap(app.buttons["Toggle sidebar"])
        try #require(app.cells["Home"].waitForExistence(timeout: timeout))
        try await waitForTransition()
        let list = conversationRow("Alex Morgan").frame
        let field = app.searchFields.firstMatch
        try tap(field.exists ? field : app.textFields.firstMatch)
        let keyboard = app.keyboards.firstMatch
        try #require(keyboard.waitForExistence(timeout: timeout))
        try await waitForTransition()
        let close = app.buttons["close"]
        Attachment.record(try #require(screenshot().pngData()), named: "sidebar-search.png")
        try #require(close.exists)
        try #require(
            close.frame.maxX <= list.maxX + 1,
            "Keep Close inside the list: \(close.frame) vs \(list)"
        )
        try #require(close.isHittable)
        close.tap()
        try #require(keyboard.waitForNonExistence(timeout: timeout))
        try #require(!app.buttons["Messages"].exists)
    }

    /// Beside an open conversation, UIKit presents focused search as Messages does: centered in
    /// the window just above the keyboard with a close button, then back in the list toolbar.
    @Test
    func testLandscapeFocusedSearchCentersAboveKeyboard() async throws {
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        // The compact cover display pushes conversations full-width without the list.
        guard isLandscape, min(window.width, window.height) >= 600 else { return }
        try await openConversation("Alex Morgan")
        let list = app.collectionViews.containing(
            .staticText,
            identifier: "Jamie Chen"
        ).firstMatch.frame
        let field = app.searchFields.firstMatch
        let search = field.exists ? field : app.textFields.firstMatch
        try #require(search.exists)
        let resting = search.frame
        try #require(
            resting.minX >= list.minX - 1 && resting.maxX <= list.maxX + 1,
            "Keep search in the list toolbar while the keyboard is hidden"
        )

        try tap(search)
        let keyboard = app.keyboards.firstMatch
        try #require(keyboard.waitForExistence(timeout: timeout), "Show the software keyboard")
        try await waitForTransition()
        let close = app.buttons["close"]
        try #require(close.isHittable, "Offer the close button beside focused search")
        let focused = search.frame.union(close.frame)
        try #require(
            abs(focused.midX - window.midX) <= 12,
            "Center focused search in the window: \(search.frame) \(close.frame) \(window)"
        )
        try #require(focused.maxX > list.maxX + 100, "Let focused search leave the list column")
        try #require(
            focused.minX >= window.minX && focused.maxX <= window.maxX,
            "Keep focused search on screen"
        )
        let keyboardTop = topOfSoftwareKeyboard(keyboard)
        try #require(
            search.frame.maxY <= keyboardTop + 1 && keyboardTop - search.frame.maxY <= 40,
            "Place focused search just above the software keyboard"
        )
        Attachment.record(try #require(screenshot().pngData()), named: "focused-search-screen.png")

        search.typeText("zzzznotfound")
        try #require(
            search.value as? String == "zzzznotfound",
            "Keep the active search text visible"
        )
        try #require(app.staticTexts["No Results"].waitForExistence(timeout: timeout))
        search.typeText(String(
            repeating: XCUIKeyboardKey.delete.rawValue,
            count: "zzzznotfound".count
        ))
        try #require(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        try #require(!(app.staticTexts["No Results"].exists))
        try checkSearchScopes(in: search)

        close.tap()
        try #require(
            keyboard.waitForNonExistence(timeout: timeout),
            "Hide the keyboard when search closes"
        )
        try await waitForTransition()
        try #require(
            abs(search.frame.minX - resting.minX) <= 1 && abs(search.frame.maxX - resting.maxX) <= 1
                && abs(search.frame.midY - resting.midY) <= 1,
            "Return search to the list toolbar"
        )
        try #require(!app.buttons["Messages"].exists, "Remove search scopes when search closes")
        try #require(app.textViews["Message"].exists, "Keep the conversation open")
    }

    private func topOfSoftwareKeyboard(_ keyboard: XCUIElement) -> CGFloat {
        // XCTest exposes the prediction row separately from the key grid.
        let predictions = app.otherElements["Typing Predictions"].firstMatch
        return predictions.exists ? min(
            predictions.frame.minY,
            keyboard.frame.minY
        ) : keyboard.frame.minY
    }

    private func checkSearchScopes(in search: XCUIElement) throws {
        let userName = app.buttons["User Name"]
        let messages = app.buttons["Messages"]
        try #require(userName.isHittable && messages.isHittable)
        try #require(userName.isSelected)
        search.typeText("LEMON CAKE")
        try #require(app.staticTexts["No Results"].waitForExistence(timeout: timeout))

        messages.tap()
        let row = conversationRow("Alex Morgan")
        try #require(row.waitForExistence(timeout: timeout))
        try #require(
            row.value as? String == "I had the lemon cake last week.",
            "Show a matching older message in the preview"
        )
        try #require(messages.isSelected && search.value as? String == "LEMON CAKE")
        let scope = userName.frame.union(messages.frame)
        let rowFrame = row.frame
        try #require(
            scope.minX >= rowFrame.minX - 1 && scope.maxX <= rowFrame.maxX + 1,
            "Keep search scopes within the visible list beside the vertical toolbar: \(scope) vs \(rowFrame)"
        )
        let gap = rowFrame.minY - scope.maxY
        try #require((10...14).contains(gap), "Leave space below the search scopes, got \(gap) pt")
        try #require(
            messages.frame.height >= 44,
            "Keep the search scope touch target at least 44 pt tall"
        )
        Attachment.record(
            try #require(screenshot().pngData()),
            named: "matching-message-screen.png"
        )

        userName.tap()
        try #require(app.staticTexts["No Results"].waitForExistence(timeout: timeout))
        try #require(userName.isSelected && search.value as? String == "LEMON CAKE")
        search.typeText(String(
            repeating: XCUIKeyboardKey.delete.rawValue,
            count: "LEMON CAKE".count
        ))
        try #require(row.waitForExistence(timeout: timeout))
        try #require(row.value as? String == "See you at two!")
    }
}
