import Testing
import XCUIAutomation

@Suite(.serialized, ZeroKitUITestDeviceTrait())
@MainActor
final class ZeroKitSnapshotTests: ZeroKitUITestSupport {
    @Test func homeScreens() async throws {
        defer { app.terminate() }
        try await assertScreen("home")
        try tap("homeRow:1")
        try show("homeDetail")
        try await assertScreen("home-detail")
    }

    @Test func conversationScreens() async throws {
        defer { app.terminate() }
        try navigate("chat")
        try show("row:0")
        try await assertScreen("conversations")

        try tap("row:0")
        try show("composer")
        try await assertScreen("conversation")

        try tap("title")
        try show("contact")
        try await assertScreen("contact")
        try tap("contactClose")
        try gone("contact")
        try await settle()

        if isSplit {
            try tap("expand")
            try expectLabel("expand", "Show Conversations")
            try await assertScreen("expanded-conversation")
        }
    }

    @Test func messageMenuAndMeetingPlace() async throws {
        defer { app.terminate() }
        try await openConversation()
        try longPress(message("Will do. See you Saturday!"))
        try show("popup:copy")
        try await assertScreen("message-menu")
        try dismissMenu()
        try await settle()

        try await openMeetingPlace()
        try await assertScreen("meeting-place")
    }

    @Test func searchAndSelection() async throws {
        defer { app.terminate() }
        try openSearch()
        try type("lemon cake", into: "search")
        try tap("scope:messages")
        try expectValue("row:0", "I had the lemon cake last week.")
        try tap("searchClose")
        try gone("searchClose")
        try await assertScreen("search-results")

        try tap("select")
        try show("done")
        try await settle()
        try tap("row:0")
        try tap("row:1")
        try expectSelected("row:0")
        try expectSelected("row:1")
        try await assertScreen("selection")
    }
}
