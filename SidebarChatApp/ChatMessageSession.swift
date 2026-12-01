import Foundation

struct Conversation: Identifiable, Sendable {
    let id = UUID()
    var title: String
}

final class ChatMessageSession {
    private(set) var conversations = (1...40).map { Conversation(title: "Sample Chat \($0)") }
    var messages: [Conversation.ID: [String]] = [:]
    var drafts: [Conversation.ID: String] = [:]

    func conversation(withID id: Conversation.ID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    func deleteConversations(_ ids: Set<Conversation.ID>) {
        conversations.removeAll { ids.contains($0.id) }
        for id in ids {
            messages.removeValue(forKey: id)
            drafts.removeValue(forKey: id)
        }
    }
}
