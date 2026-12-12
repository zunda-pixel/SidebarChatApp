import Foundation
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class PortraitContactInspectorUITests: SnapshotUITestSupport {
    @Test
    func testPortraitContactClosesWithoutOverflow() async throws {
        defer { app.terminate() }
        try #require(!isLandscape && app.windows.firstMatch.frame.width >= 600)
        try await openConversation("Jamie Chen")
        let title = app.navigationBars.buttons["Jamie Chen"].firstMatch
        try tap(title)
        try await waitForTransition()
        let card = app.collectionViews["Contact details"]
        try #require(card.waitForExistence(timeout: timeout))
        Attachment.record(app.screenshot().pngRepresentation, named: "jamie-contact.png")
        let close = app.buttons["Close"]
        try #require(close.exists && close.isHittable, "Expose Close without opening a menu")
        #expect(abs(close.frame.minX - card.frame.minX - 20) <= 1)
        #expect(abs(close.frame.midY - title.frame.midY) <= 1)
        #expect(close.frame.width >= 44 && close.frame.height >= 44)
        try tap(close)
        try await waitForTransition()
        #expect(!card.exists)
        #expect(title.isHittable)
    }

    @Test
    func testPortraitLeadingTitleClearsBack() async throws {
        defer { app.terminate() }
        try #require(!isLandscape)
        app.terminate()
        app.launchEnvironment["TEST_LEADING_CONTACT_TITLE"] = "1"
        app.launch()
        try await openConversation("Alex Morgan")
        let title = app.navigationBars.buttons["Alex Morgan"].firstMatch
        let back = app.buttons["Back"].firstMatch
        let gap = title.frame.minX - back.frame.maxX
        try #require(gap > 0 && gap < 20, "Exercise leading placement beside Back")
        for _ in 0..<2 {
            try tap(title)
            try #require(app.buttons["Close"].waitForExistence(timeout: timeout))
            #expect(title.frame.minX > back.frame.maxX)
            try tap(title)
            try await waitForTransition()
            #expect(!app.buttons["Close"].exists)
            #expect(abs(title.frame.minX - back.frame.maxX - gap) <= 1)
        }
        try tap(back)
        try #require(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
    }

    @Test
    func testPortraitContactTilesBesideConversation() async throws {
        defer { app.terminate() }
        try #require(!isLandscape)
        try await openConversation("Alex Morgan")
        let latest = try element("See you at two!")
        let originalGap = app.textViews["Message"].frame.minY - latest.frame.maxY
        let fullWidth = app.textViews["Message"].frame.width
        #expect(fullWidth > app.windows.firstMatch.frame.width * 0.85)
        #expect(!app.buttons["Close"].exists)
        let title = app.navigationBars.buttons["Alex Morgan"].firstMatch
        let back = app.buttons["Back"].firstMatch
        let originalTitleX = title.frame.minX
        #expect(title.frame.minX > back.frame.maxX)
        for closeWithTitle in [false, true] {
            try tap(title)
            try await waitForTransition()
            let close = app.buttons["Close"]
            let composer = app.textViews["Message"]
            let window = app.windows.firstMatch.frame
            try #require(close.waitForExistence(timeout: timeout))
            #expect(close.isHittable, "Make Close directly tappable without opening the overflow menu")
            #expect(title.frame.minX > back.frame.maxX)
            #expect(close.frame.minX > window.midX - 30, "Place contact in the trailing column")
            #expect(close.frame.minY < 80, "Use a full-height inspector, not a sheet")
            #expect(composer.frame.maxX <= close.frame.minX + 20, "Tile conversation beside contact")
            #expect(composer.frame.width < fullWidth - 200)
            #expect(abs(composer.frame.minY - latest.frame.maxY - originalGap) <= 1, "Keep the newest message above the composer")
            #expect(!app.tabBars.firstMatch.exists)
            Attachment.record(app.screenshot().pngRepresentation, named: "portrait-contact-inspector.png")
            if closeWithTitle {
                try tap(title)
            } else {
                try tap(close)
            }
            try await waitForTransition()
            #expect(abs(app.textViews["Message"].frame.width - fullWidth) <= 1)
            #expect(!app.buttons["Close"].exists)
            #expect(title.frame.minX > back.frame.maxX)
            #expect(abs(title.frame.minX - originalTitleX) <= 1)
            #expect(abs(app.textViews["Message"].frame.minY - latest.frame.maxY - originalGap) <= 1)
        }
        try tap(back)
        try await waitForTransition()
        try #require(app.tabBars.buttons["Chat"].exists)
        #expect(conversationRow("Alex Morgan").exists)
        try await openConversation("Jamie Chen")
        try tap(app.buttons["Back"].firstMatch)
        try await waitForTransition()
        #expect(app.tabBars.buttons["Chat"].exists)
    }
}
