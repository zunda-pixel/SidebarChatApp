import UIKit

final class ChatDetailViewController: UIViewController {
    var conversationTitle: String? {
        didSet {
            guard oldValue != conversationTitle else { return }
            setNeedsUpdateProperties()
        }
    }
    var onTitleTap: ((String) -> Void)?
    private lazy var titleButton = ConversationTitleButton(
        name: "",
        primaryAction: UIAction { [weak self] _ in
            guard let self, let conversationTitle else { return }
            onTitleTap?(conversationTitle)
        }
    )

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.configureConversationTitleAppearance()
        titleButton.isHidden = true
        navigationItem.titleView = titleButton
    }

    override func updateProperties() {
        super.updateProperties()
        if navigationItem.title != conversationTitle {
            navigationItem.title = conversationTitle
        }
        titleButton.isHidden = conversationTitle == nil
        guard let conversationTitle, titleButton.name != conversationTitle else { return }
        titleButton.name = conversationTitle
        titleButton.sizeToFit()
    }

    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? {
        // The flipped message list's logical top is next to the composer.
        if edge == .top {
            return nil
        }
        return super.contentScrollView(for: edge)
    }
}
