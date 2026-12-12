import UIKit

/// Keeps a wide portrait conversation and its contact in native split columns.
final class CompactContactInspectorViewController: UIViewController, UINavigationControllerDelegate, UISplitViewControllerDelegate {
    private let split = UISplitViewController(style: .doubleColumn)
    private let onClosed: () -> Void
    private var isClosingContact = false
    private let messages: ChatMessagesViewController
    let conversationNavigation: UINavigationController
    private(set) var isContactVisible = false

    init(conversation: UIViewController, messages: ChatMessagesViewController, name: String, onClosed: @escaping () -> Void) {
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
        // Back belongs to the outer stack. A lone fixed-space item is ignored when
        // the status area pushes the local title to the leading edge.
        let backSpace = UIView(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
        backSpace.isUserInteractionEnabled = false
        let spacer = UIBarButtonItem(customView: backSpace)
        spacer.hidesSharedBackground = true
        conversation.navigationItem.setLeftBarButton(spacer, animated: false)
        #if DEBUG
        // Reproduce the leading placement used with a crowded device status area.
        if ProcessInfo.processInfo.environment["TEST_LEADING_CONTACT_TITLE"] == "1" {
            conversation.navigationItem.style = .editor
        }
        #endif
        split.setViewController(UIViewController(), for: .primary)
        split.setViewController(conversationNavigation, for: .secondary)
        split.setViewController(makeContactInspector(name: name), for: .inspector)
        // UIKit remembers the last inspector visibility even across launches.
        split.hide(.inspector)
        conversationNavigation.delegate = self
        split.delegate = self
        navigationItem.configureConversationTitleAppearance()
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

    private func makeContactInspector(name: String) -> UINavigationController {
        let inspector = UINavigationController(rootViewController: ContactDetailViewController(name: name))
        inspector.barContainerBehavior = .local
        // On Duo, Live Activities can send even a high-priority bar item to More.
        // Keep Close on the inspector, aligned with its bar but outside item layout.
        var configuration = UIButton.Configuration.glass()
        configuration.cornerStyle = .capsule
        configuration.image = UIImage(systemName: "xmark")
        configuration.preferredSymbolConfigurationForImage = .init(pointSize: 20, weight: .medium)
        configuration.baseForegroundColor = .label
        let close = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            self?.closeContact()
        })
        close.accessibilityLabel = "Close"
        close.translatesAutoresizingMaskIntoConstraints = false
        inspector.view.addSubview(close)
        NSLayoutConstraint.activate([
            close.leadingAnchor.constraint(equalTo: inspector.navigationBar.leadingAnchor, constant: 20),
            close.topAnchor.constraint(equalTo: inspector.navigationBar.topAnchor),
            close.widthAnchor.constraint(equalToConstant: 48),
            close.heightAnchor.constraint(equalTo: close.widthAnchor)
        ])
        return inspector
    }

    func toggleContact() {
        if isContactVisible {
            closeContact()
        } else {
            // Lay out the contact before UIKit animates the column, so its header doesn't
            // animate from empty frames on the first presentation.
            if let inspector = split.viewController(for: .inspector), inspector.viewIfLoaded?.window == nil {
                inspector.view.frame.size = CGSize(width: split.minimumInspectorColumnWidth, height: view.bounds.height)
                inspector.view.layoutIfNeeded()
            }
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
            onClosed()
        }
    }

    func releaseConversation() {
        let item = conversationNavigation.viewControllers.first?.navigationItem
        item?.setLeftBarButton(nil, animated: false)
        (item?.titleView as? ConversationTitleButton)?.showsContact = false
        conversationNavigation.setViewControllers([], animated: false)
    }
}
