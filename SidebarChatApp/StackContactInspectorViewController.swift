import UIKit

/// Keeps a wide portrait conversation and its contact in native split columns.
final class StackContactInspectorViewController: UIViewController,
    UINavigationControllerDelegate,
    UISplitViewControllerDelegate
{
    private let split = UISplitViewController(style: .doubleColumn)
    private let onContactClosed: () -> Void
    private enum ContactState { case hidden, visible, closing }
    private var contactState = ContactState.hidden
    private let messages: ChatMessagesViewController
    let conversationNavigation: UINavigationController
    var isContactVisible: Bool { contactState == .visible }

    init(
        conversation: UIViewController,
        messages: ChatMessagesViewController,
        name: String,
        onContactClosed: @escaping () -> Void
    ) {
        self.onContactClosed = onContactClosed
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
        let contact = ContactDetailViewController(name: name) { [weak self] in
            self?.closeContact()
        }
        split.setViewController(
            UINavigationController(rootViewController: contact),
            for: .inspector
        )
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

    func toggleContact() {
        if isContactVisible {
            closeContact()
        } else {
            // Lay out the contact before UIKit animates the column, so its header doesn't
            // animate from empty frames on the first presentation.
            if let inspector = split.viewController(for: .inspector),
               inspector.viewIfLoaded?.window == nil {
                inspector.view.frame.size = CGSize(
                    width: split.minimumInspectorColumnWidth,
                    height: view.bounds.height
                )
                inspector.view.layoutIfNeeded()
            }
            setContactVisible(true)
        }
    }

    func closeContact() {
        guard isContactVisible else { return }
        setContactVisible(false)
    }

    private func setContactVisible(_ visible: Bool) {
        contactState = visible ? .visible : .closing
        let title = conversationNavigation.viewControllers.first?.navigationItem.titleView
            as? ConversationTitleButton
        title?.showsContact = visible
        messages.preserveReadingPosition {
            if visible { split.show(.inspector) } else { split.hide(.inspector) }
            view.layoutIfNeeded()
        }
    }

    func navigationController(
        _ navigationController: UINavigationController,
        willShow controller: UIViewController,
        animated: Bool
    ) {
        // Meeting Place owns its own Back action; the conversation uses its parent stack's Back.
        navigationItem.setHidesBackButton(
            controller !== navigationController.viewControllers.first,
            animated: animated
        )
    }

    func navigationController(
        _ navigationController: UINavigationController,
        didShow controller: UIViewController,
        animated: Bool
    ) {
        navigationItem.setHidesBackButton(
            controller !== navigationController.viewControllers.first,
            animated: false
        )
    }

    func splitViewController(
        _ splitViewController: UISplitViewController,
        didHide column: UISplitViewController.Column
    ) {
        guard column == .inspector, contactState == .closing else { return }
        contactState = .hidden
        DispatchQueue.main.async { [weak self] in
            guard let self, !isContactVisible else { return }
            onContactClosed()
        }
    }

    func releaseConversation() {
        let item = conversationNavigation.viewControllers.first?.navigationItem
        item?.setLeftBarButton(nil, animated: false)
        (item?.titleView as? ConversationTitleButton)?.showsContact = false
        conversationNavigation.setViewControllers([], animated: false)
    }
}
