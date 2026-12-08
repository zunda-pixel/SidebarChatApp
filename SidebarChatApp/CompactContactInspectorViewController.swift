import UIKit

/// Keeps a wide portrait conversation and its contact in native split columns.
final class CompactContactInspectorViewController: UIViewController, UINavigationControllerDelegate, UISplitViewControllerDelegate {
    private let split = UISplitViewController(style: .doubleColumn)
    private let onClosed: (CompactContactInspectorViewController) -> Void
    private var isClosingContact = false
    private let messages: ChatMessagesViewController
    let conversationNavigation: UINavigationController
    private(set) var isContactVisible = false

    init(conversation: UIViewController, messages: ChatMessagesViewController, onClosed: @escaping (CompactContactInspectorViewController) -> Void) {
        self.onClosed = onClosed
        self.messages = messages
        conversationNavigation = UINavigationController(rootViewController: conversation)
        super.init(nibName: nil, bundle: nil)
        split.traitOverrides.horizontalSizeClass = .regular
        split.preferredSplitBehavior = .tile
        split.preferredDisplayMode = .secondaryOnly
        split.displayModeButtonVisibility = .never
        split.presentsWithGesture = false
        split.minimumSecondaryColumnWidth = 0
        split.minimumInspectorColumnWidth = 320
        conversationNavigation.barContainerBehavior = .local
        split.setViewController(UIViewController(), for: .primary)
        split.setViewController(conversationNavigation, for: .secondary)
        conversationNavigation.delegate = self
        split.delegate = self
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationItem.compactScrollEdgeAppearance = appearance

    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(split)
        split.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(split.view)
        NSLayoutConstraint.activate([
            split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            split.view.topAnchor.constraint(equalTo: view.topAnchor),
            split.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        split.didMove(toParent: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func toggleContact(named name: String) {
        if isContactVisible {
            closeContact()
        } else {
            let contact = ContactDetailViewController(name: name) { [weak self] in self?.closeContact() }
            split.setViewController(UINavigationController(rootViewController: contact), for: .inspector)
            (conversationNavigation.viewControllers.first?.navigationItem.titleView as? ConversationTitleButton)?.showsContact = true
            isClosingContact = false
            isContactVisible = true
            preserveReadingPosition { split.show(.inspector) }
        }
    }

    func closeContact() {
        guard isContactVisible else { return }
        isContactVisible = false
        isClosingContact = true
        (conversationNavigation.viewControllers.first?.navigationItem.titleView as? ConversationTitleButton)?.showsContact = false
        preserveReadingPosition { split.hide(.inspector) }
    }

    private func preserveReadingPosition(_ change: () -> Void) {
        let position = messages.scrollPosition()
        let trailingEdge = messages.trailingEdge
        change()
        view.layoutIfNeeded()
        messages.restoreScrollPosition(position)
        messages.view.layoutIfNeeded()
        messages.animateTrailingEdge(from: trailingEdge)
    }

    func navigationController(
        _ navigationController: UINavigationController, willShow controller: UIViewController, animated: Bool
    ) {
        // Meeting Place owns its own Back action; the conversation uses its parent stack's Back.
        navigationItem.setHidesBackButton(controller !== navigationController.viewControllers.first, animated: animated)
    }

    func navigationController(
        _ navigationController: UINavigationController, didShow controller: UIViewController, animated: Bool
    ) {
        navigationItem.setHidesBackButton(controller !== navigationController.viewControllers.first, animated: false)
    }

    func splitViewController(_ splitViewController: UISplitViewController, didHide column: UISplitViewController.Column) {
        guard column == .inspector, isClosingContact, !isContactVisible else { return }
        isClosingContact = false
        DispatchQueue.main.async { [weak self] in
            guard let self, !isContactVisible else { return }
            onClosed(self)
        }
    }

    func releaseConversation() {
        conversationNavigation.setViewControllers([], animated: false)
    }
}
