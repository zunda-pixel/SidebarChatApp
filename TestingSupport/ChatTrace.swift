import AnimationTesting

/// The app emits static signposts. Traces and the Swift Testing adapter use the same
/// identifiers as strings, and budget checks match those identifiers with selectors.
struct ChatEvent: Sendable {
    let signpost: StaticString
    let name: String
    var selector: ElementSelector { ElementSelector(name) }

    private init(_ signpost: StaticString) {
        self.signpost = signpost
        name = signpost.description
    }

    static let open = ChatEvent("transition.open")
    static let sidebar = ChatEvent("transition.sidebar")
    static let detailSize = ChatEvent("transition.detailSize")
    static let openHostRestore = ChatEvent("title.openHostRestore")
    static let contactHostRestore = ChatEvent("title.hostRestore")
    static let resizeHostRestore = ChatEvent("title.resizeHostRestore")
    static let dividerHostRestore = ChatEvent("title.dividerHostRestore")
    static let messageSize = ChatEvent("message.size")
    static let messageDisplay = ChatEvent("message.display")
    static let messageSend = ChatEvent("message.send")
    static let textClipped = ChatEvent("message.text.clipped")
}

/// Keys shared by the state probe and checks in both targets.
enum ChatStateKey: String {
    case listSelection, detailConversation, pendingConversation, conversationSelected
    case detailTitle, detailExpanded, messages, contactShown, titleAlignmentActive
    case sidebar, placement, compactDetail, orientation
}
