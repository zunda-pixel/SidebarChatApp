import UIKit

final class ChatMessageSession {
    private var deletedConversations: Set<String> = []
    var messages: [String: [String]] = [:]
    var drafts: [String: String] = [:]

    var conversations: [String] {
        (1...40).map { "Sample Chat \($0)" }.filter { !deletedConversations.contains($0) }
    }

    func deleteConversations(_ titles: Set<String>) {
        deletedConversations.formUnion(titles)
        for title in titles {
            messages.removeValue(forKey: title)
            drafts.removeValue(forKey: title)
        }
    }
}
