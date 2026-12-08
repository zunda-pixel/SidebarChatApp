import Foundation
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class PortraitContactInspectorUITests: SnapshotUITestSupport {
    @Test
    func testPortraitContactTilesBesideConversation() async throws {
        defer { app.terminate() }
        try #require(!isLandscape)
        try await openConversation("Alex Morgan")
        let latest = try element("See you at two!")
        let originalGap = app.textViews["Message"].frame.minY - latest.frame.maxY
        let fullWidth = app.textViews["Message"].frame.width
        for closeWithTitle in [false, true] {
            try tap(app.navigationBars.buttons["Alex Morgan"].firstMatch)
            try await waitForTransition()
            let close = app.buttons["Close"]
            let composer = app.textViews["Message"]
            let window = app.windows.firstMatch.frame
            try #require(close.waitForExistence(timeout: timeout))
            #expect(close.frame.minX > window.midX - 30, "Place contact in the trailing column")
            #expect(close.frame.minY < 80, "Use a full-height inspector, not a sheet")
            #expect(composer.frame.maxX <= close.frame.minX + 20, "Tile conversation beside contact")
            #expect(composer.frame.width < fullWidth - 200)
            #expect(abs(composer.frame.minY - latest.frame.maxY - originalGap) <= 1, "Keep the newest message above the composer")
            #expect(!app.tabBars.firstMatch.exists)
            Attachment.record(app.screenshot().pngRepresentation, named: "portrait-contact-inspector.png")
            if closeWithTitle {
                try tap(app.navigationBars.buttons["Alex Morgan"].firstMatch)
            } else {
                try tap(close)
            }
            try await waitForTransition()
            #expect(abs(app.textViews["Message"].frame.width - fullWidth) <= 1)
            #expect(!app.buttons["Close"].exists)
            #expect(abs(app.textViews["Message"].frame.minY - latest.frame.maxY - originalGap) <= 1)
        }
        try tap(app.buttons["Back"].firstMatch)
        try await waitForTransition()
        try #require(app.tabBars.buttons["Chat"].exists)
        #expect(conversationRow("Alex Morgan").exists)
        try await openConversation("Jamie Chen")
        try tap(app.buttons["Back"].firstMatch)
        try await waitForTransition()
        #expect(app.tabBars.buttons["Chat"].exists)
    }
}
