import Foundation

struct Conversation: Identifiable, Sendable {
    let id = UUID()
    var title: String
}

struct ChatMessage: Identifiable, Sendable {
    let id = UUID()
    let text: String
    let isOutgoing: Bool
    let sentAt: Date
    var opensMeetingPlace = false
}

final class ChatMessageSession: NSObject {
    static let didChangeMessages = Notification.Name("ChatMessageSession.didChangeMessages")
    private static let conversationIDKey = "conversationID"

    static func changedConversationID(in notification: Notification) -> Conversation.ID? {
        notification.userInfo?[conversationIDKey] as? Conversation.ID
    }

    private static let sampleLatestMessage = "See you at two!"
    private(set) var conversations = [
        "Alex Morgan",
        "Jamie Chen",
        "Sam Rivera",
        "Jordan Park",
        "Avery Brooks",
        "Taylor Reed",
        "Casey Patel",
        "Riley Kim",
        "Morgan Shaw",
        "Cameron Lee",
        "Drew Foster",
        "Quinn Davis",
        "Reese Howard",
        "Rowan Bell",
        "Parker Scott",
        "Blair Nguyen",
        "Sage Allen",
        "Ellis Young",
        "Kendall Ross",
        "Skyler Hall",
        "Emery Ward",
        "Logan Hughes",
        "Finley Clark",
        "Hayden Cole",
        "Dylan Lewis",
        "Jules Diaz",
        "Robin Lane",
        "Milan Shah",
        "Arden Stone",
        "Wren Baker",
        "Ari Nair",
        "Remy Price",
        "Sidney Wood",
        "Toby Hill",
        "Shiloh Gray",
        "Noel Cruz",
        "Devon Owen",
        "Marley King",
        "Frankie Wells",
        "Harper Fox"
    ].map { Conversation(title: $0) }
    private var histories: [Conversation.ID: [ChatMessage]] = [:]
    var drafts: [Conversation.ID: String] = [:]
    private(set) var deletionGeneration = 0
    var messageIDs: Set<ChatMessage.ID> { Set(histories.values.joined().lazy.map(\.id)) }

    func conversation(withID id: Conversation.ID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    func history(for conversation: Conversation) -> [ChatMessage] {
        if let history = histories[conversation.id] { return history }
        let history = sampleMessages(for: conversation.title)
        histories[conversation.id] = history
        return history
    }

    func latestMessage(for id: Conversation.ID) -> String {
        guard let history = histories[id] else { return Self.sampleLatestMessage }
        return history.last?.text ?? ""
    }

    func send(_ text: String, in id: Conversation.ID) -> ChatMessage? {
        guard histories[id] != nil else { return nil }
        let message = ChatMessage(text: text, isOutgoing: true, sentAt: .now)
        histories[id]?.append(message)
        notifyMessagesChanged(in: id)
        return message
    }

    func deleteMessage(_ messageID: ChatMessage.ID, in id: Conversation.ID) {
        guard let index = histories[id]?.firstIndex(where: { $0.id == messageID }) else { return }
        histories[id]?.remove(at: index)
        deletionGeneration += 1
        notifyMessagesChanged(in: id)
    }

    private func notifyMessagesChanged(in id: Conversation.ID) {
        NotificationCenter.default.post(
            name: Self.didChangeMessages,
            object: self,
            userInfo: [Self.conversationIDKey: id]
        )
    }

    private func sampleMessages(for title: String) -> [ChatMessage] {
        var date = Date.now.addingTimeInterval(-3600)
        func message(
            _ text: String,
            isOutgoing: Bool,
            opensMeetingPlace: Bool = false
        ) -> ChatMessage {
            date = date.addingTimeInterval(60)
            return ChatMessage(
                text: text,
                isOutgoing: isOutgoing,
                sentAt: date,
                opensMeetingPlace: opensMeetingPlace
            )
        }

        return [
            message("Welcome to \(title).", isOutgoing: false),
            message("Hi! What are your plans for the weekend?", isOutgoing: true),
            message(
                "I'm free on Saturday. A new cafe opened near the station. Want to try it?",
                isOutgoing: false
            ),
            message("Sounds good. Let's meet at the station entrance at 2 p.m.", isOutgoing: true),
            message("Sure. I'll send you the cafe's location.", isOutgoing: false),
            message("Thanks! I'm looking forward to it.", isOutgoing: true),
            message("Open Meeting Place", isOutgoing: false, opensMeetingPlace: true),
            message("Got it. Is that the north entrance?", isOutgoing: true),
            message("Yes, by the ticket machines.", isOutgoing: false),
            message("Perfect. I'll be coming by train.", isOutgoing: true),
            message("Which line are you taking?", isOutgoing: false),
            message("The express. It gets in at 1:52.", isOutgoing: true),
            message("That's plenty of time. The cafe is a five-minute walk.", isOutgoing: false),
            message("Do we need a reservation?", isOutgoing: true),
            message(
                "They don't take reservations, but there are usually seats after lunch.",
                isOutgoing: false
            ),
            message("Have you tried anything there yet?", isOutgoing: true),
            message("I had the lemon cake last week.", isOutgoing: false),
            message("That sounds good. I'll try a slice.", isOutgoing: true),
            message("They make their own iced tea, too.", isOutgoing: false),
            message("Let's grab a table outside if it's sunny.", isOutgoing: true),
            message("Good idea. There's a covered patio if it rains.", isOutgoing: false),
            message("Want to stop by the bookstore afterward?", isOutgoing: true),
            message("Sure. I have a book to pick up there.", isOutgoing: false),
            message("What did you order?", isOutgoing: true),
            message("A guide to walking trails around the city.", isOutgoing: false),
            message("Bring it along. We can pick a trail for next time.", isOutgoing: true),
            message("Will do. See you Saturday!", isOutgoing: false),
            message(Self.sampleLatestMessage, isOutgoing: true)
        ]
    }

    func deleteConversations(_ ids: Set<Conversation.ID>) {
        conversations.removeAll { ids.contains($0.id) }
        for id in ids {
            if histories.removeValue(forKey: id) != nil { deletionGeneration += 1 }
            drafts.removeValue(forKey: id)
        }
    }
}
