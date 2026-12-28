import Testing
import UIKit
import XCUIAutomation

@Suite(.serialized, ZeroKitUITestDeviceTrait())
@MainActor
final class ZeroKitChatUITests: ZeroKitUITestSupport {
    @Test func homeNavigationAndAddingItems() async throws {
        defer { app.terminate() }
        #expect(try show("nav:home").isSelected)
        try tap("homeRow:1")
        try expectLabel("homeDetail", "Item 1")
        try await settle()
        try tap("back")
        try gone("homeDetail")
        try show("homeRow:1")

        try tap("homeAdd")
        let home = try show("home")
        for _ in 0..<12 {
            if element("homeRow:21").exists && element("homeRow:21").frame.height >= 50 { break }
            drag(home, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.3))
        }
        try expectLabel("homeRow:21", "Item 21")
        #expect(!element("homeRow:22").exists)
        try tap("homeRow:21")
        try expectLabel("homeDetail", "Item 21")
        try await settle()
        try tap("back")
        try gone("homeDetail")
        try show("homeRow:21")
    }

    @Test func conversationsOpenAtLatestMessageAndRetainDrafts() async throws {
        defer { app.terminate() }
        try navigate("chat")
        try expectValue("row:0", "See you at two!")
        try expectSelected("nav:chat")
        try tap("row:0")
        try expectLabel("title", "Alex Morgan")
        try await settle()

        let latest = try #require(message("See you at two!").exists ? message("See you at two!") : nil)
        #expect(latest.frame.maxY <= element("composer").frame.minY)
        #expect(message("Will do. See you Saturday!").frame.minX < latest.frame.minX)
        #expect(!element("send").exists)
        if isSplit {
            try expectSelected("row:0")
            #expect(element("list").frame.maxX <= element("messages").frame.minX + 1)
        } else {
            try gone("nav:chat")
            try show("back")
        }

        let initialHeight = element("composer").frame.height
        try type("First draft", into: "composer")
        try show("send")
        try await switchConversation(to: 1)
        try expectLabel("title", "Jamie Chen")
        try expectValue("composer", "")
        try type("Second draft", into: "composer")

        try await switchConversation(to: 0)
        try expectLabel("title", "Alex Morgan")
        try expectValue("composer", "First draft")

        let original = XCUIDevice.shared.orientation
        let wasLandscape = app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height
        XCUIDevice.shared.orientation = wasLandscape ? .portrait : .landscapeLeft
        try wait("Rotate the conversation") {
            let size = self.app.windows.firstMatch.frame.size
            return (size.width > size.height) != wasLandscape
        }
        try await settle()
        try expectLabel("title", "Alex Morgan")
        try expectValue("composer", "First draft")
        XCUIDevice.shared.orientation = original == .unknown ? (wasLandscape ? .landscapeLeft : .portrait) : original
        try wait("Restore the original orientation") {
            let size = self.app.windows.firstMatch.frame.size
            return (size.width > size.height) == wasLandscape
        }
        try await settle()
        try expectValue("composer", "First draft")

        try show("composer").coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        app.typeText("\nSecond line")
        try expectValue("composer", "First draft\nSecond line")
        #expect(element("composer").frame.height > initialHeight)
        try tap("send")
        try wait("Show the sent multiline message") {
            self.message("First draft\nSecond line").exists
        }
        try gone("send")
        try expectValue("composer", "")
        try await settle()
        #expect(message("First draft\nSecond line").frame.maxY <= element("composer").frame.minY)

        try await showConversationList()
        try expectValue("row:0", "First draft\nSecond line")
        try await switchConversation(to: 1)
        try expectValue("composer", "Second draft")
        #expect(!message("First draft\nSecond line").exists)
    }

    @Test func searchFiltersNamesAndMessages() async throws {
        defer { app.terminate() }
        try navigate("chat")
        try show("list")
        if !isSplit { #expect(!element("search").exists) }
        try openSearch()
        try type("Jamie", into: "search")
        try expectSelected("scope:user")
        try show("row:1")
        try gone("row:0")

        try tap("scope:messages")
        try expectSelected("scope:messages")
        try expectValue("search", "Jamie")
        try expectValue("row:1", "Welcome to Jamie Chen.")

        try tap("searchClear")
        try expectValue("search", "")
        try show("row:0")
        try type("lemon cake", into: "search")
        try expectValue("row:0", "I had the lemon cake last week.")
        try expectValue("row:1", "I had the lemon cake last week.")

        try tap("scope:user")
        try gone("row:0")
        try tap("scope:messages")
        try show("row:1")
        try tap("searchClose")
        try gone("searchClose")
        try tap("row:1")
        try expectLabel("title", "Jamie Chen")
        try await settle()

        try await showConversationList()
        if !element("search").exists {
            drag(try show("list"), from: CGVector(dx: 0.5, dy: 0.25), to: CGVector(dx: 0.5, dy: 0.5))
        }
        try expectValue("search", "lemon cake")
        try tap("searchClear")
        try expectValue("row:0", "See you at two!")
        try type("zzzzzz", into: "search")
        try gone("row:0")
        try gone("row:1")
        try tap("searchClear")
        try show("row:0")
        try tap("searchClose")
        try gone("searchClose")
    }

    @Test func messageMenuCopiesPastesAndDeletes() async throws {
        defer { app.terminate() }
        try await openConversation()
        try longPress(message("Will do. See you Saturday!"))
        let copy = try show("popup:copy")
        let delete = try show("popup:delete")
        #expect(copy.label == "Copy")
        #expect(delete.label == "Delete")
        #expect(copy.frame.minY < delete.frame.minY)
        try await settle()
        try dismissMenu()
        try wait("Restore the message after dismissing its menu") {
            self.message("Will do. See you Saturday!").exists
        }

        try longPress(message("Will do. See you Saturday!"))
        try tap("popup:copy")
        try gone("popup:copy")
        try longPress(try show("composer"))
        let paste = try show("popup:paste")
        try await settle()
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            let visibleKeyboard = keyboard.frame.intersection(app.windows.firstMatch.frame)
            if !visibleKeyboard.isNull && !visibleKeyboard.isEmpty {
                #expect(paste.frame.maxY <= visibleKeyboard.minY)
            }
        }
        try tap("popup:paste")
        try expectValue("composer", "Will do. See you Saturday!")

        try longPress(message("See you at two!"))
        let deleteMessage = try show("popup:delete")
        try await settle()
        if keyboard.exists {
            let visibleKeyboard = keyboard.frame.intersection(app.windows.firstMatch.frame)
            if !visibleKeyboard.isNull && !visibleKeyboard.isEmpty {
                #expect(deleteMessage.frame.maxY <= visibleKeyboard.minY)
            }
        }
        try tap("popup:delete")
        try gone("popup:delete")
        try wait("Remove the deleted message") { !self.message("See you at two!").exists }
        try await settle()
        try await showConversationList()
        try expectValue("row:0", "Will do. See you Saturday!")
        try expectValue("row:1", "See you at two!")
    }

    @Test func multipleSelectionDeletesOnlyConfirmedConversations() async throws {
        defer { app.terminate() }
        try await openConversation()
        try await showConversationList()
        try tap("select")
        try show("done")
        try await settle()
        #expect(!(try show("trash")).isEnabled)
        try tap("row:1")
        try expectSelected("row:1")
        try tap("row:1")
        try expectSelected("row:1", false)
        try tap("row:1")
        try tap("row:2")
        try expectSelected("row:1")
        try expectSelected("row:2")
        if isSplit { try expectLabel("summaryCount", "2 Conversations Selected") }
        try tap("done")
        try show("select")
        try await settle()
        if isSplit {
            try expectLabel("title", "Alex Morgan")
        } else {
            try show("row:0")
            #expect(!element("composer").exists)
        }

        try await showConversationList()
        try tap("select")
        try await settle()
        try tap("row:0")
        try tap("row:1")
        try tap("trash")
        try expectLabel("popup:delete", "Delete 2 Conversations")
        try tap("popup:cancel")
        try gone("popup:cancel")
        try show("row:0")
        try show("row:1")

        try tap("trash")
        try tap("popup:delete")
        try gone("row:0")
        try gone("row:1")
        try show("row:2")
        try tap("done")
        try show("select")
        try gone("composer")

        app.terminate()
        app.launch()
        try navigate("chat")
        try show("row:0")
        try show("row:1")
    }

    @Test func swipeAndLongPressDeleteIndividualConversations() async throws {
        defer { app.terminate() }
        try navigate("chat")
        let row = try show("row:1")
        try await settle()
        let frame = row.frame
        drag(from: CGPoint(x: frame.minX + frame.width * 0.75, y: frame.midY),
             to: CGPoint(x: frame.minX + frame.width * 0.75 - 110, y: frame.midY))
        try tap("swipeDelete:1")
        try expectLabel("popup:delete", "Delete Conversation")
        try tap("popup:cancel")
        try gone("popup:cancel")
        try show("row:1")
        #expect(!element("composer").exists)

        try await settle()
        if !element("swipeDelete:1").exists {
            let f = try show("row:1").frame
            drag(from: CGPoint(x: f.minX + f.width * 0.75, y: f.midY),
                 to: CGPoint(x: f.minX + f.width * 0.75 - 110, y: f.midY))
        }
        try tap("swipeDelete:1")
        try tap("popup:delete")
        try gone("row:1")
        try show("row:0")

        try longPress(try show("row:2"))
        try tap("popup:delete")
        try expectLabel("popup:delete", "Delete Conversation")
        try tap("popup:delete")
        try gone("row:2")
        try show("row:0")
        try show("row:3")
    }

    @Test func contactDetailsCanBeEditedAndClosed() async throws {
        defer { app.terminate() }
        try await openConversation()
        let latest = message("See you at two!")
        let gap = element("composer").frame.minY - latest.frame.maxY
        try tap("title")
        try expectLabel("contactDisplayName", "Alex Morgan")
        try await settle()
        #expect(try show("mail:email").label == "email, alex.morgan@example.com")

        try tap("contactEdit")
        try expectValue("contactName", "Alex Morgan")
        try tap("contactCancel")
        try expectLabel("contactDisplayName", "Alex Morgan")

        try tap("contactEdit")
        let field = try show("contactName")
        try await settle()
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        app.typeText(" Jr")
        try expectValue("contactName", "Alex Morgan Jr")
        try tap("contactSave")
        try expectLabel("contactDisplayName", "Alex Morgan Jr")

        let toggle = element("contactToggle:0")
        for _ in 0..<5 {
            if toggle.exists && toggle.frame.height >= 50
                && toggle.frame.minY > element("contactClose").frame.maxY
                && toggle.frame.maxY < app.windows.firstMatch.frame.maxY - 20 { break }
            drag(try show("contact"), from: CGVector(dx: 0.5, dy: 0.75), to: CGVector(dx: 0.5, dy: 0.4))
        }
        try expectValue("contactToggle:0", "Off")
        try tap("contactToggle:0")
        try expectValue("contactToggle:0", "On")

        try tap("contactClose")
        try gone("contact")
        try expectLabel("title", "Alex Morgan Jr")
        try await settle()
        #expect(abs((element("composer").frame.minY - latest.frame.maxY) - gap) <= 1)

        try tap("title")
        try show("contactClose")
        try await settle()
        try tap("contactClose")
        try gone("contactClose")
        try await showConversationList()
        try expectLabel("row:0", "Alex Morgan Jr")
    }

    @Test func meetingPlaceReturnsToConversation() async throws {
        defer { app.terminate() }
        try await openConversation()
        try await openMeetingPlace()
        if isSplit { try show("list") }
        try tap("back")
        try gone("meeting")
        try expectLabel("title", "Alex Morgan")

        try await openMeetingPlace()
        if isSplit {
            try tap("row:1")
            try gone("meeting")
            try expectLabel("title", "Jamie Chen")
        } else {
            try tap("back")
            try gone("meeting")
            try tap("back")
            try show("nav:chat")
            try show("row:1")
        }
    }

    @Test func conversationPanesResizeAndClose() async throws {
        defer { app.terminate() }
        try await openConversation()
        if !isSplit {
            let window = app.windows.firstMatch.frame
            drag(from: CGPoint(x: 5, y: window.midY), to: CGPoint(x: window.width * 0.8, y: window.midY))
            try gone("composer")
            try show("nav:chat")
            try show("row:0")
            return
        }

        let listWidth = element("list").frame.width
        let detailWidth = element("messages").frame.width
        try tap("expand")
        try expectLabel("expand", "Show Conversations")
        try gone("list")
        try await settle()
        #expect(element("messages").frame.width > detailWidth)
        try tap("expand")
        try expectLabel("expand", "Expand Conversation")
        try show("list")
        try await settle()
        #expect(abs(element("list").frame.width - listWidth) <= 1)

        let divider = try show("divider").frame
        drag(from: CGPoint(x: divider.midX, y: divider.midY),
             to: CGPoint(x: divider.midX - 40, y: divider.midY))
        try await settle()
        let resized = element("list").frame.width
        #expect(resized < listWidth - 10)
        #expect(element("messages").frame.width > detailWidth + 10)

        try tap("expand")
        try gone("list")
        try await settle()
        try tap("expand")
        try show("list")
        try await settle()
        #expect(abs(element("list").frame.width - resized) <= 1)

        try tap("row:0")
        try gone("composer")
        try show("nav:chat")
        try await settle()
        try tap("row:1")
        try expectLabel("title", "Jamie Chen")
        try await settle()
        try navigate("home")
        try show("homeRow:1")
    }

    @Test func scrollingRevealsHistoryAndReturnsToLatestMessage() async throws {
        defer { app.terminate() }
        try await openConversation()
        let messages = try show("messages")
        let latest = message("See you at two!")
        try #require(latest.exists)
        drag(messages, from: CGVector(dx: 0.5, dy: 0.35), to: CGVector(dx: 0.5, dy: 0.7))
        try await settle()
        let history = message("See you at two!")
        #expect(!history.exists || history.frame.minY >= element("composer").frame.minY - 1)

        for _ in 0..<4 {
            drag(messages, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.3))
            if latest.exists && latest.frame.maxY <= element("composer").frame.minY { break }
        }
        try await settle()
        try #require(latest.exists)
        #expect(latest.frame.maxY <= element("composer").frame.minY)

        let before = latest.frame
        drag(messages, from: CGVector(dx: 0.8, dy: 0.5), to: CGVector(dx: 0.4, dy: 0.5))
        try await settle()
        #expect(abs(latest.frame.minX - before.minX) <= 1)
        #expect(abs(latest.frame.minY - before.minY) <= 1)
    }
}
