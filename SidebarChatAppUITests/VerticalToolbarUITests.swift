import Foundation
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class VerticalToolbarUITests: SnapshotUITestSupport {
    @Test
    func testLandscapeConversationSizeControlsUseVerticalToolbar() async throws {
        defer { app.terminate() }
        try #require(isLandscape)
        try await openConversation("Alex Morgan")
        let expand = app.buttons["Expand Conversation"]
        try requireVerticalControl(expand)
        #expect(!app.buttons["Add Item"].exists, "Do not retain Home's toolbar action in Chat")
        #expect(
            app.staticTexts["Conversations"].firstMatch.frame.minX >= 0,
            "Keep the conversation list title on screen"
        )
        Attachment.record(app.screenshot().pngRepresentation, named: "split-control.png")
        let initial = expand.frame
        try tap(expand)
        try await waitForTransition()
        let restore = app.buttons["Show Conversations"]
        try requireVerticalControl(restore)
        #expect(abs(restore.frame.midX - initial.midX) <= 1)
        #expect(abs(restore.frame.midY - initial.midY) <= 1)
        Attachment.record(app.screenshot().pngRepresentation, named: "expanded-control.png")
        try tap(restore)
        try await waitForTransition()
        try requireVerticalControl(app.buttons["Expand Conversation"])
        try tap(app.navigationBars.buttons["Alex Morgan"].firstMatch)
        try #require(app.buttons["Close"].waitForExistence(timeout: timeout))
        #expect(!app.buttons["Expand Conversation"].exists)
        try tap(app.buttons["Close"])
        try await waitForTransition()
        try requireVerticalControl(app.buttons["Expand Conversation"])
        try tap(app.buttons["Toggle sidebar"])
        try await waitForTransition()
        #expect(!app.buttons["Expand Conversation"].exists)
        #expect(!app.buttons["Add Item"].exists)
        try tap(conversationRow("Alex Morgan"))
        try await waitForTransition()
        try requireVerticalControl(app.buttons["Expand Conversation"])
    }

    private func requireVerticalControl(_ button: XCUIElement) throws {
        try #require(button.waitForExistence(timeout: timeout))
        let window = app.windows.firstMatch.frame
        #expect(
            button.frame.minX >= window.maxX - 84,
            "Place the size control inside the right vertical toolbar"
        )
        #expect(
            button.frame.midY >= 120 && button.frame.midY <= 180,
            "Place the size control below the clock and connectivity indicator"
        )
    }
}
