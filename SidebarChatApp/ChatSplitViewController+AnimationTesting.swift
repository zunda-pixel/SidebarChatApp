import AnimationTesting
import UIKit
import UIKitCorePrivate

extension ChatSplitViewController {
    /// Elements and state for Animation Testing scenarios.
    func installAnimationTestingProbes(_ probe: AnimationProbe) {
        probe.track("list") { [weak self] in self?.list.view }
        probe.track("divider") { [weak self] in self?.separator }
        probe.track("grip.list") { [weak self] in self?.dividerHandle.listHalf.capsule }
        probe.track("grip.detail") { [weak self] in self?.dividerHandle.detailHalf.capsule }
        probe.track("title.list") { [weak self] in
            self?.listColumn.navigationController.flatMap {
                label(
                    in: $0.navigationBar,
                    text: "Conversations"
                )
            }
        }
        probe.track("title.detail") { [weak self] in
            // The title is the glass capsule, so track its leading edge rather than the name inside it.
            guard let self, detailTitle != nil else { return nil }
            return detail.navigationItem.titleView as? ConversationTitleButton
        }
        probe.track("title.content") { [weak self] in
            self?.detail.navigationItem.titleView?.subviews.first { $0 is UIStackView }
        }
        probe.track("detail") { [weak self] in self?.messages.view }
        probe.track("composer") { [weak self] in self?.messages.composer }
        probe.track("select") { [weak self] in self?.list.selectBar }
        probe.track("select.label") { [weak self] in
            self.flatMap { label(in: $0.list.selectBar, text: "Select") }
        }
        // The list's native search field as drawn, including the glass UIKit hosts outside the list.
        // Searching the window every frame would add work to the measured transitions, so reuse
        // the field while it stays in this window.
        weak var search: UIView?
        probe.track("search") { [weak self] in
            guard let window = self?.view.window else { return nil }
            if let search, search.window === window { return search }
            search = floatingSearchControl(in: window)
            return search
        }
        probe.trackGroup("message.") { [weak self] in
            self?.messages.visibleMessageViews(prefix: "message.", view: \.bubbleView) ?? []
        }
        probe.trackGroup("text.") { [weak self] in
            self?.messages.visibleMessageViews(prefix: "text.", view: \.textView) ?? []
        }
    }

    var animationTestingState: [String: String] {
        func title(_ id: Conversation.ID?) -> String {
            id.flatMap { messageSession.conversation(withID: $0)?.title } ?? "none"
        }
        return [
            ChatStateKey.listSelection.rawValue: title(list.selectedConversationID),
            ChatStateKey.detailConversation.rawValue: title(selection.detailID),
            ChatStateKey.pendingConversation.rawValue: title(selection.pendingID),
            ChatStateKey.conversationSelected.rawValue: "\(selection.isSelected)",
            ChatStateKey.detailTitle.rawValue: detail.navigationItem.title ?? "none",
            ChatStateKey.detailExpanded.rawValue: "\(detailIsExpanded)",
            ChatStateKey.messages.rawValue: "\(messages.messageCount)",
            ChatStateKey.contactShown.rawValue: "\(showsContact)",
            ChatStateKey.titleAlignmentActive.rawValue: "\(titleAligner.isActive)",
            ChatStateKey.sidebar.rawValue: tabBarController.map { $0.sidebar.isHidden
                ? "hidden"
                : "visible" } ?? "unavailable",
        ]
    }

    func toggleRowForTesting(_ row: Int) {
        list.handleRowTap(at: IndexPath(item: row, section: 0))
    }

    func toggleContactForTesting() {
        (detail.navigationItem.titleView as? UIButton)?.sendActions(for: .primaryActionTriggered)
    }
}

@MainActor
private func label(in view: UIView, text: String) -> UILabel? {
    if let label = view as? UILabel, label.text == text { return label }
    for subview in view.subviews {
        if let label = label(in: subview, text: text) { return label }
    }
    return nil
}
