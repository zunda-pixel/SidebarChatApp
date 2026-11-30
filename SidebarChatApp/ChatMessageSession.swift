import UIKit

final class ChatMessageSession {
    private static let deletedConversationsKey = "DeletedSampleConversations"
    private var deletedConversations = Set(UserDefaults.standard.stringArray(forKey: deletedConversationsKey) ?? [])
    var messages: [String: [String]] = [:]
    var drafts: [String: String] = [:]

    var conversations: [String] {
        (1...40).map { "Sample Chat \($0)" }.filter { !deletedConversations.contains($0) }
    }

    func deleteConversations(_ titles: Set<String>) {
        deletedConversations.formUnion(titles)
        UserDefaults.standard.set(deletedConversations.sorted(), forKey: Self.deletedConversationsKey)
        for title in titles {
            messages.removeValue(forKey: title)
            drafts.removeValue(forKey: title)
        }
    }
}
