import UIKit

final class ChatDetailViewController: UIViewController {
    var conversationTitle: String? {
        didSet {
            guard oldValue != conversationTitle else { return }
            setNeedsUpdateProperties()
        }
    }
    var onShowContact: ((String) -> Void)?

    override func updateProperties() {
        super.updateProperties()
        navigationItem.setConversationTitle(conversationTitle) { [weak self] name in
            self?.onShowContact?(name)
        }
    }

    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? {
        // The flipped message list's logical top is next to the composer.
        if edge == .top {
            return nil
        }
        return super.contentScrollView(for: edge)
    }
}
