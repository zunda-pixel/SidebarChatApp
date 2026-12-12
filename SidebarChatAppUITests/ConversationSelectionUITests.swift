import Foundation
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class ConversationSelectionUITests: SnapshotUITestSupport {
    @Test
    func testCheckedConversationBackground() async throws {
        defer { app.terminate() }
        try tap(chatTab)
        try tap(app.buttons["Select"])
        try #require(app.buttons["Done"].waitForExistence(timeout: timeout))
        let jamie = conversationRow("Jamie Chen")
        let sam = conversationRow("Sam Rivera")
        try tap(jamie)
        try tap(sam)
        try await waitForTransition()

        let window = app.windows.firstMatch.frame
        let row = jamie.frame
        let next = sam.frame
        let checked = screenshot()
        Attachment.record(try #require(checked.pngData()), named: "checked-rows.png")
        let padding = CGPoint(x: row.midX, y: row.minY + 5)
        let fill = color(at: padding, in: checked)
        let plain = color(at: CGPoint(x: row.midX, y: row.minY - 5), in: checked)
        if min(window.width, window.height) < 600 {
            let gray = isDark
                ? RGB(red: 58, green: 58, blue: 60)
                : RGB(red: 209, green: 209, blue: 214)
            #expect(fill.isClose(to: gray, tolerance: 4))
            // Include the space behind the vertical toolbar on the cover display.
            for x in [window.minX + 3, window.maxX - 3] {
                for y in [padding.y, next.maxY - 5] {
                    let corner = color(at: CGPoint(x: x, y: y), in: checked)
                    #expect(corner.isClose(to: gray, tolerance: 4))
                }
            }
            let circle = color(at: CGPoint(x: row.minX + 28, y: row.midY - 6), in: checked)
            #expect(circle.blue > circle.red + 100)
        } else {
            #expect(fill.blue > fill.red + 100)
            for x in [row.minX + 3, row.maxX - 3] {
                let edge = color(at: CGPoint(x: x, y: padding.y), in: checked)
                #expect(edge.isClose(to: plain, tolerance: 4))
            }
        }

        try tap(jamie)
        let remaining = screenshot()
        #expect(color(at: padding, in: remaining).isClose(to: plain, tolerance: 4))
        let stillChecked = color(at: CGPoint(x: next.midX, y: next.minY + 5), in: remaining)
        #expect(stillChecked.isClose(to: fill, tolerance: 4))
    }

    @Test
    func testLandscapeSelectionWorksAtMinimumListWidth() async throws {
        defer { app.terminate() }
        try #require(isLandscape, "Selection detail uses split Chat")
        app.terminate()
        app.launchArguments = UITestAppConfiguration.launchArguments(listFraction: 0.29)
        app.launch()

        try await openConversation("Taylor Reed")
        let alex = conversationRow("Alex Morgan")
        try #require(abs(alex.frame.width - 280) <= 1, "Use the minimum list width")
        try tap(app.buttons["Select"])
        let done = app.buttons["Done"]
        try #require(done.waitForExistence(timeout: timeout))
        #expect(abs(alex.frame.width - 280) <= 1, "Keep the minimum width while selecting")
        try tap(conversationRow("Jamie Chen"))
        try #require(app.staticTexts["1 Conversation Selected"].exists)
        try tap(done)
        try #require(app.textViews["Message"].waitForExistence(timeout: timeout))
        #expect(abs(alex.frame.width - 280) <= 1, "Keep the chosen list width after Done")
    }

    @Test
    func testLandscapeSelectionCountReplacesAndRestoresTheConversation() async throws {
        defer { app.terminate() }
        try #require(isLandscape, "Selection detail uses split Chat")
        try await openConversation("Alex Morgan")
        try tap(app.buttons["Select"])
        try #require(app.staticTexts["0 Conversations Selected"].waitForExistence(timeout: timeout))
        try #require(!app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(
            app.buttons["Delete Selected Conversations"].value as? String
                == "0 conversations selected"
        )
        try #require(!(app.textViews["Message"].exists))
        try #require(!(app.navigationBars.buttons["Alex Morgan"].exists))
        try tap(conversationRow("Jamie Chen"))
        try #require(app.staticTexts["1 Conversation Selected"].exists)
        try #require(app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(
            app.buttons["Delete Selected Conversations"].value as? String
                == "1 conversation selected"
        )
        try tap(conversationRow("Sam Rivera"))
        try #require(app.staticTexts["2 Conversations Selected"].exists)
        try #require(
            app.buttons["Delete Selected Conversations"].value as? String
                == "2 conversations selected"
        )
        try tap(conversationRow("Jamie Chen"))
        try #require(app.staticTexts["1 Conversation Selected"].exists)
        try #require(app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(
            app.buttons["Delete Selected Conversations"].value as? String
                == "1 conversation selected"
        )
        try tap(conversationRow("Sam Rivera"))
        try #require(app.staticTexts["0 Conversations Selected"].exists)
        try #require(!app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(
            app.buttons["Delete Selected Conversations"].value as? String
                == "0 conversations selected"
        )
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
        try #require(
            app.buttons["Delete Selected Conversations"].value as? String
                == "0 conversations selected"
        )
        try tap(conversationRow("Jamie Chen"))
        try #require(app.staticTexts["1 Conversation Selected"].exists)
        try #require(app.buttons["Delete Selected Conversations"].isEnabled)
        try #require(
            app.buttons["Delete Selected Conversations"].value as? String
                == "1 conversation selected"
        )
        try tap(app.buttons["Done"])
        try #require(!(app.staticTexts["1 Conversation Selected"].exists))
        try #require(!(app.textViews["Message"].exists))
        try #require(conversationRow("Alex Morgan").isHittable)
    }

    @Test
    func testLandscapeOpeningSidebarEndsSelection() async throws {
        defer { app.terminate() }
        try #require(isLandscape)
        try tap(chatTab)
        try await waitForTransition()
        let hideSidebar = app.buttons["Hide Sidebar"]
        if hideSidebar.isHittable {
            try tap(hideSidebar)
            try await waitForTransition()
        }
        let jamie = conversationRow("Jamie Chen")
        let select = app.buttons["Select"]
        for withConversation in [false, true] {
            if withConversation {
                try tap(jamie)
                try #require(app.textViews["Message"].waitForExistence(timeout: timeout))
                try await waitForTransition()
            }
            try tap(select)
            try #require(
                app.staticTexts["0 Conversations Selected"].waitForExistence(timeout: timeout)
            )
            if !withConversation { try tap(jamie) }
            let summary = app.staticTexts[withConversation
                ? "0 Conversations Selected"
                : "1 Conversation Selected"]
            try #require(summary.exists)
            try tap(app.buttons["Toggle sidebar"])
            try await waitForTransition()
            let sidebar = app.cells["Home"]
            try #require(sidebar.isHittable && jamie.isHittable && select.isHittable)
            #expect(jamie.frame.minX >= sidebar.frame.maxX)
            #expect(jamie.frame.maxX >= app.windows.firstMatch.frame.maxX - 100)
            #expect(!summary.exists && !app.buttons["Done"].exists)
            #expect(!app.buttons["Delete Selected Conversations"].exists)
            #expect(!app.textViews["Message"].exists)
        }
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
        try #require(
            app.buttons["Delete Selected Conversations"].value as? String
                == "1 conversation selected"
        )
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
