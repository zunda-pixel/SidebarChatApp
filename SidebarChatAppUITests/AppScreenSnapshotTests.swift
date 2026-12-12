import Foundation
import Testing
import XCUIAutomation

/// Full-screen snapshots of each screen of the app, to catch unintended visual changes.
///
/// Each test needs one layout: inner portrait with bottom tabs or landscape with the sidebar.
/// The runner excludes the other layout before execution. Run them through `tests/ui_snapshots.py`, which rotates the simulator, fixes the
/// status bar at 9:41 and switches the appearance, so the screenshots do not depend on the clock.
@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class AppScreenSnapshotTests: SnapshotUITestSupport {
    // MARK: - Inner portrait, bottom tabs

    @Test
    func testPortraitHome() async throws {
        defer { app.terminate() }
        try requirePortrait()
        try await assertScreen(named: "home")
    }

    @Test
    func testPortraitHomeDetail() async throws {
        defer { app.terminate() }
        try requirePortrait()
        try tap(app.staticTexts["Item 3"])
        try #require(app.navigationBars["Item 3"].waitForExistence(timeout: timeout), "Push Item 3")
        try await assertScreen(named: "home-detail")
    }

    @Test
    func testPortraitChatList() async throws {
        defer { app.terminate() }
        try requirePortrait()
        try tap(chatTab)
        try #require(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        try await assertScreen(named: "chat-list")
    }

    @Test
    func testPortraitChatSelection() async throws {
        defer { app.terminate() }
        try requirePortrait()
        try tap(chatTab)
        try tap(app.buttons["Select"])
        try #require(app.buttons["Done"].waitForExistence(timeout: timeout), "Enter selection mode")
        try tap(conversationRow("Jamie Chen"))
        try tap(conversationRow("Sam Rivera"))
        try await assertScreen(named: "chat-selection")
    }

    @Test
    func testPortraitConversation() async throws {
        defer { app.terminate() }
        try requirePortrait()
        try await openConversation("Taylor Reed")
        try await assertScreen(named: "conversation")
    }

    @Test
    func testPortraitMeetingPlace() async throws {
        defer { app.terminate() }
        try requirePortrait()
        try await openConversation("Taylor Reed")
        try await openMeetingPlace()
        try await assertScreen(named: "meeting-place")
    }

    @Test
    func testPortraitContact() async throws {
        defer { app.terminate() }
        try requirePortrait()
        try await openConversation("Taylor Reed")
        try openContact("Taylor Reed")
        try await assertScreen(named: "contact")
    }

    // MARK: - Landscape, sidebar

    @Test
    func testLandscapeHome() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await showHomeSidebar()
        try await assertScreen(named: "home")
    }

    @Test
    func testLandscapeHomeDetail() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await showHomeSidebar()
        try tap(app.staticTexts["Item 3"])
        try #require(app.navigationBars["Item 3"].waitForExistence(timeout: timeout), "Push Item 3")
        try await assertScreen(named: "home-detail")
    }

    @Test
    func testLandscapeChatList() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try tap(chatTab)
        try #require(conversationRow("Alex Morgan").waitForExistence(timeout: timeout))
        try await assertScreen(named: "chat-list")
    }

    @Test
    func testLandscapeConversation() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await openConversation("Taylor Reed")
        // Select's native glass extends beyond its accessibility frame; its visible capsule is 48 pt.
        try #require(
            abs((app.buttons["Taylor Reed"].frame.height) - (48)) <= (1),
            "Match the visible Select capsule without enlarging the inner padding"
        )
        try await assertScreen(named: "conversation")
    }

    @Test
    func testLandscapeOldestMessageKeepsTitleGapDuringResize() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await openConversation("Taylor Reed")
        let composer = app.textViews["Message"]
        for _ in 0..<8 {
            let start = composer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 300)))
        }
        try await waitForTransition()
        let oldest = app.collectionViews.cells.containing(
            .staticText,
            identifier: "Welcome to Taylor Reed."
        ).firstMatch
        try #require(oldest.waitForExistence(timeout: timeout))
        let title = app.navigationBars.buttons["Taylor Reed"].firstMatch
        #expect(abs(oldest.frame.minY - title.frame.maxY - 39.7) <= 1)
        Attachment.record(app.screenshot().pngRepresentation, named: "oldest-split.png")
        try tap(app.buttons["Expand Conversation"])
        try await waitForTransition()
        #expect(abs(oldest.frame.minY - title.frame.maxY - 39.7) <= 1)
        Attachment.record(app.screenshot().pngRepresentation, named: "oldest-expanded.png")
        try tap(app.buttons["Show Conversations"])
        try await waitForTransition()
        #expect(abs(oldest.frame.minY - title.frame.maxY - 39.7) <= 1)
        Attachment.record(app.screenshot().pngRepresentation, named: "oldest-restored.png")
    }

    @Test
    func testLandscapeExpandedConversation() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await openConversation("Taylor Reed")
        try tap(app.buttons["Expand Conversation"])
        try #require(app.buttons["Show Conversations"].waitForExistence(timeout: timeout), "Expand")
        try await assertScreen(named: "conversation-expanded")
    }

    @Test
    func testLandscapeTiledSidebar() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await openConversation("Taylor Reed")
        try tap(app.buttons["Toggle sidebar"])
        try #require(app.cells["Home"].waitForExistence(timeout: timeout), "Open the tiled sidebar")
        try await assertScreen(named: "chat-tiled-sidebar")
    }

    @Test
    func testLandscapeChatSelection() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await openConversation("Taylor Reed")
        try tap(app.buttons["Select"])
        try #require(app.buttons["Done"].waitForExistence(timeout: timeout), "Enter selection mode")
        try tap(conversationRow("Jamie Chen"))
        try tap(conversationRow("Sam Rivera"))
        try await assertScreen(named: "chat-selection")
    }

    @Test
    func testLandscapeMeetingPlace() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await openConversation("Taylor Reed")
        let conversationTitleBeforePush = app.navigationBars.buttons["Taylor Reed"].firstMatch.frame
        try await openMeetingPlace()
        try await assertScreen(named: "meeting-place")
        let title = app.navigationBars["Meeting Place"].staticTexts["Meeting Place"]
        let location = app.staticTexts["2 p.m. at the station entrance"]
        let back = app.buttons["Back"].firstMatch
        try #require(title.exists && location.exists && back.exists)
        #expect(
            abs(title.frame.minX - location.frame.minX) <= 1,
            "Keep the destination title at the detail pane's leading edge"
        )
        #expect(
            back.frame.minX >= app.windows.firstMatch.frame.maxX - 84,
            "Keep the native Back control in the right vertical toolbar"
        )
        try tap(back)
        let conversationTitle = app.navigationBars.buttons["Taylor Reed"].firstMatch
        let composer = app.textViews["Message"]
        try #require(conversationTitle.waitForExistence(timeout: timeout))
        try await waitForTransition()
        #expect(composer.isHittable)
        let sizeControl = app.buttons["Expand Conversation"]
        try #require(sizeControl.waitForExistence(timeout: timeout))
        #expect(
            sizeControl.frame.minX >= app.windows.firstMatch.frame.maxX - 84
                && sizeControl.frame.midY >= 120 && sizeControl.frame.midY <= 180,
            "Restore the size control in the vertical toolbar after Back"
        )
        #expect(
            abs(conversationTitle.frame.minX - conversationTitleBeforePush.minX) <= 1
                && abs(conversationTitle.frame.minY - conversationTitleBeforePush.minY) <= 1,
            "Restore the local conversation title when returning from the destination"
        )
    }

    @Test
    func testLandscapeContact() async throws {
        defer { app.terminate() }
        try requireLandscape()
        try await openConversation("Taylor Reed")
        try openContact("Taylor Reed")
        let card = app.collectionViews["Contact details"]
        try #require(card.waitForExistence(timeout: timeout))
        try #require(
            card.frame.width >= 403,
            "Preserve the original 404 pt inspector, including its 84 pt toolbar safe area"
        )
        try await assertScreen(named: "contact")
    }

    // MARK: - Steps

    private func requirePortrait() throws {
        try #require(!(isLandscape), "Rotate the device to portrait for this layout")
    }

    private func requireLandscape() throws {
        try #require(isLandscape, "Rotate the device to landscape for this layout")
    }

    /// Scrolls back to the Meeting Place message and opens it.
    private func openMeetingPlace() async throws {
        let button = app.buttons["Open Meeting Place"]
        let messages = app.textViews["Message"]
        for _ in 0..<8 where !(button.exists && button.isHittable) {
            // The message list is flipped: dragging down shows older messages.
            let start = messages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 300)))
        }
        try tap(button)
        try #require(
            app.navigationBars["Meeting Place"].waitForExistence(timeout: timeout),
            "Open Meeting Place"
        )
    }

    private func showHomeSidebar() async throws {
        // UIKit remembers whether the sidebar was visible before the last launch.
        let hide = app.buttons["Hide Sidebar"]
        if !hide.exists {
            try tap(app.buttons["Toggle sidebar"])
            try #require(hide.waitForExistence(timeout: timeout))
            try await waitForTransition()
        }
    }

    /// Opens the contact from the conversation title capsule.
    private func openContact(_ name: String) throws {
        try tap(app.navigationBars.buttons[name])
        try #require(
            app.buttons["Call"].waitForExistence(timeout: timeout),
            "Open \(name)'s contact"
        )
        #expect(!app.buttons["Edit"].exists)
    }

    /// Waits for transitions and scroll indicators to settle, then compares the whole screen.
    private func assertScreen(
        named name: String,
        fileID: StaticString = #fileID,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line,
        column: UInt = #column
    ) async throws {
        try await Task.sleep(for: .seconds(2))
        try assertScreenshot(
            of: app.windows.firstMatch.frame,
            named: name,
            fileID: fileID,
            file: file,
            testName: testName,
            line: line,
            column: column
        )
    }
}
