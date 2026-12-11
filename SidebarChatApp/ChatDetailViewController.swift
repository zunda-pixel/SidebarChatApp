import UIKit

final class ChatDetailViewController: UIViewController {
    var conversationTitle: String? {
        didSet {
            guard oldValue != conversationTitle else { return }
            setNeedsUpdateProperties()
        }
    }
    var onShowContact: ((String) -> Void)?
    private lazy var titleButton = ConversationTitleButton(name: "", primaryAction: UIAction { [weak self] _ in
        guard let self, let conversationTitle else { return }
        onShowContact?(conversationTitle)
    })

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.configureConversationTitleAppearance()
        // Construct the native glass control while setting up the offscreen pane.
        _ = titleButton
    }

    override func updateProperties() {
        super.updateProperties()
        if navigationItem.title != conversationTitle {
            navigationItem.title = conversationTitle
        }
        guard let conversationTitle else {
            if navigationItem.titleView != nil { navigationItem.titleView = nil }
            return
        }
        if titleButton.name != conversationTitle {
            titleButton.name = conversationTitle
            titleButton.sizeToFit()
        }
        if navigationItem.titleView !== titleButton {
            navigationItem.titleView = titleButton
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
