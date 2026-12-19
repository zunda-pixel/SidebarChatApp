import Foundation

struct ConversationSearch: Equatable {
    enum Scope: Int, CaseIterable {
        case userName
        case messages

        var title: String {
            switch self {
            case .userName: "User Name"
            case .messages: "Messages"
            }
        }
    }

    var text = ""
    var scope: Scope = .userName

    var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    func results(
        in session: ChatMessageSession
    ) -> (ids: [Conversation.ID], previews: [Conversation.ID: String]) {
        let query = self.query
        guard !query.isEmpty else { return (session.conversations.map(\.id), [:]) }

        var previews: [Conversation.ID: String] = [:]
        let ids = session.conversations.compactMap { conversation -> Conversation.ID? in
            switch scope {
            case .userName:
                guard conversation.title.localizedStandardContains(query) else { return nil }
            case .messages:
                let history = session.history(for: conversation)
                guard let match = history.last(where: { $0.text.localizedStandardContains(query) }) else {
                    return nil
                }
                previews[conversation.id] = match.text
            }
            return conversation.id
        }
        return (ids, previews)
    }
}
