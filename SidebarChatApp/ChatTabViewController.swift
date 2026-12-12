import UIKit
import UIKitCorePrivate

enum ChatPresentation {
    case compact
    case split
}

final class ChatTabViewController: UINavigationController, UITabBarController.Sidebar.Delegate,
    UINavigationControllerDelegate
{
    private let messageSession = ChatMessageSession()
    private lazy var chat = ChatSplitViewController(messageSession: messageSession)
    private lazy var compactList = ChatListViewController(presentation: .compact, messageSession: messageSession)
    private lazy var compactMessages = ChatMessagesViewController(presentation: .compact, messageSession: messageSession)
    private lazy var compactListPane = ChatInputPane(content: compactList)
    private lazy var compactDetailPane = ChatInputPane(content: compactMessages, inputBar: compactMessages.composer)
    private var compactInspector: CompactContactInspectorViewController?
    private var compactDetailDestination: UIViewController { compactInspector ?? compactDetailPane }
    private var presentation = ChatPresentation.split
    private var usesCompactStack: Bool { presentation == .compact }
    private var contentLayoutUpdatePending = false
    private var rotation: UUID?
    private var hostingSidebarButtonPreference: Bool?

    var splitChat: ChatSplitViewController { chat }
    var compactState: (usesCompactStack: Bool, title: String?) {
        (usesCompactStack, viewControllers.contains(compactDetailDestination) ? compactDetailPane.navigationItem.title : nil)
    }

    var hasSelectedSplitConversation: Bool {
        !usesCompactStack && chat.selection.selectedID != nil
    }

    var hasConversationContent: Bool { currentConversation != nil || chat.hasSelectionSummary }

    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        tabBarController?.sidebar.isAvailable == true ? .disabled : .automatic
    }

    init() {
        super.init(navigationBarClass: ChatNavigationBar.self, toolbarClass: nil)
        // Forward conversation actions to the window's vertical toolbar.
        // The split columns own their distinct local title bars.
        barContainerBehavior = .automatic
        setViewControllers([chat], animated: false)
        delegate = self
        compactListPane.title = "Conversations"
        // Lead with the title, as the split list does.
        compactListPane.navigationItem.style = .editor
        compactListPane.navigationItem.backButtonDisplayMode = .minimal
        compactList.onSelectionChange = { [weak self] id in
            guard let id else { return }
            self?.openCompactConversation(id)
        }
        compactDetailPane.navigationItem.backButtonDisplayMode = .minimal
        compactMessages.onOpenMeetingPlace = { [weak self] in
            guard let self, topViewController === compactDetailDestination, transitionCoordinator == nil else { return }
            let destination = MeetingPlaceViewController()
            if let compactInspector {
                compactInspector.conversationNavigation.pushViewController(destination, animated: true)
            } else {
                pushViewController(destination, animated: true)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateContentLayout()
        tabBarController?.sidebar.delegate = self
        if hasSelectedSplitConversation { tabBarController?.sidebar.preferredLayout = .overlap }
        if let tabs = tabBarController,
           let configuration = visualStyle(of: tabs)?.configuration,
           configuration.responds(to: #selector(setter: TabBarControllerAdaptiveConfiguration.wantsSidebarButtonInHostingNavigationBar)) {
            hostingSidebarButtonPreference = configuration.wantsSidebarButtonInHostingNavigationBar
            configuration.wantsSidebarButtonInHostingNavigationBar = false
        }
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let tabs = tabBarController, let hostingSidebarButtonPreference {
            visualStyle(of: tabs)?.configuration?.wantsSidebarButtonInHostingNavigationBar = hostingSidebarButtonPreference
            self.hostingSidebarButtonPreference = nil
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        AppInstrumentation.shared.event("navigation.sizeChange", input: [
            "from": "\(view.bounds.size)", "to": "\(size)",
            "window": "\(view.window?.bounds.size ?? .zero)", "transform": "\(coordinator.targetTransform)"
        ])
        // A tiled sidebar also resizes this navigation controller, without rotating its window.
        guard !coordinator.targetTransform.isIdentity else {
            super.viewWillTransition(to: size, with: coordinator)
            requestContentLayoutUpdate()
            return
        }
        let transition = UUID()
        rotation = transition
        let keepSidebarClosed = hasConversationContent
            && (tabBarController?.sidebar.preferredPlacement == .tabBar || tabBarController?.sidebar.isHidden == true)
        super.viewWillTransition(to: size, with: coordinator)
        let restoreSidebar = { [weak self] in
            guard let self, keepSidebarClosed,
                  let sidebar = tabBarController?.sidebar, sidebar.preferredPlacement == .sidebar else { return }
            sidebar.preferredLayout = .overlap
            sidebar.isHidden = true
        }
        if !coordinator.animate(alongsideTransition: { _ in restoreSidebar() }, completion: { [weak self] _ in
            guard let self, rotation == transition else { return }
            restoreSidebar()
            rotation = nil
            requestContentLayoutUpdate()
        }) {
            restoreSidebar()
            rotation = nil
            requestContentLayoutUpdate()
        }
    }

    func requestContentLayoutUpdate() {
        DispatchQueue.main.async { [weak self] in self?.updateContentLayout() }
    }

    private func updateContentLayout() {
        guard rotation == nil, compactInspector?.isContactVisible != true else { return }
        guard let tabs = tabBarController else { return }
        let target: ChatPresentation = tabs.sidebar.preferredPlacement == .tabBar ? .compact : .split
        guard target != presentation, !contentLayoutUpdatePending else { return }
        if let coordinator = transitionCoordinator {
            contentLayoutUpdatePending = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.contentLayoutUpdatePending = false
                    self.updateContentLayout()
                }
            }
            if contentLayoutUpdatePending { return }
        }

        applyContentLayout(target, state: captureState())
    }

    private var currentConversation: Conversation.ID? {
        usesCompactStack
            ? (viewControllers.contains(compactDetailDestination) ? compactMessages.conversationID : nil)
            : chat.selection.selectedID
    }

    /// Capture the outgoing layout before UIKit changes the placement or the reading position.
    private struct LayoutState {
        let conversation: Conversation.ID?
        let scrollPosition: ChatMessagesViewController.ScrollPosition?
        let search: ConversationSearch
        let contactName: String?
    }

    private func captureState(includingContact: Bool = false) -> LayoutState {
        let id = currentConversation
        return LayoutState(
            conversation: id,
            scrollPosition: usesCompactStack ? compactMessages.scrollPosition() : chat.messageScrollPosition,
            search: usesCompactStack ? compactList.search : chat.search,
            contactName: includingContact ? id.flatMap { messageSession.conversation(withID: $0)?.title } : nil
        )
    }

    private func usesInspector(for size: CGSize) -> Bool {
        min(size.width, size.height) >= 600
    }

    func prepareDetailRotation(to target: ChatPresentation, size: CGSize) -> (() -> Void)? {
        let wantsInspector = usesInspector(for: size)
        // Keep the live inspector through inner display rotations while a contact is open.
        if compactInspector?.isContactVisible == true, wantsInspector { return nil }
        let adaptsInspector = target == .compact && usesCompactStack && (compactInspector != nil) != wantsInspector
        guard target != presentation || adaptsInspector, currentConversation != nil else { return nil }

        let compactContact = compactInspector?.isContactVisible == true
            || (compactDetailPane.presentedViewController as? UINavigationController)?
                .topViewController is ContactDetailViewController
        let state = captureState(includingContact: chat.showsContact || compactContact)
        return { [weak self] in
            guard let self else { return }
            if target == .split || adaptsInspector, compactContact {
                compactDetailPane.dismiss(animated: false)
            }
            if adaptsInspector {
                if wantsInspector {
                    setViewControllers([compactListPane], animated: false)
                    installCompactInspector()
                } else {
                    releaseCompactInspector()
                }
                installCompactDetail(size: size)
                compactMessages.restoreScrollPosition(state.scrollPosition)
            } else {
                applyContentLayout(target, state: state, destinationSize: size)
            }
            // Install the contact before the first rotation frame without animating from empty frames.
            if target == .compact, let name = state.contactName {
                UIView.animate(withDuration: 0) { self.showCompactContact(named: name, animated: false) }
            }
        }
    }

    private func installCompactDetail(size: CGSize?) {
        prepareDestination(compactDetailDestination, size: size)
        setViewControllers([compactListPane, compactDetailDestination], animated: false)
    }

    private func applyContentLayout(_ target: ChatPresentation, state: LayoutState, destinationSize: CGSize? = nil) {
        guard target != presentation, let sidebar = tabBarController?.sidebar else { return }
        presentation = target
        (navigationBar as? ChatNavigationBar)?.passesThroughBackground = target == .split
        switch target {
        case .compact:
            compactList.setSearch(state.search)
            if destinationSize == nil { chat.restoreConversation(nil) }
            if let conversation = state.conversation {
                configureCompactConversation(conversation, size: destinationSize ?? view.bounds.size)
                compactMessages.restoreScrollPosition(state.scrollPosition)
                installCompactDetail(size: destinationSize)
            } else {
                setViewControllers([compactListPane], animated: false)
            }
            updateCompactTabBar(animated: false)
        case .split:
            chat.setSearch(state.search)
            compactList.clearSelection()
            if destinationSize == nil { clearCompactDetail() }
            chat.restoreConversation(state.conversation, scrollPosition: state.scrollPosition)
            prepareDestination(chat, size: destinationSize)
            if let name = state.contactName {
                UIView.animate(withDuration: 0) { self.chat.showContact(named: name) }
            }
            setViewControllers([chat], animated: false)
            tabBarController?.setTabBarHidden(false, animated: false)
            sidebar.preferredLayout = state.conversation == nil ? .tile : .overlap
            if state.conversation != nil {
                sidebar.isHidden = true
                if destinationSize == nil { chat.refreshRestoredDetailToolbar() }
            }
        }
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    private func clearCompactDetail() {
        releaseCompactInspector()
        compactMessages.showConversation(nil)
    }

    func finishDetailRotation() {
        // UIKit draws the outgoing messages and inspector until the rotation completes.
        switch presentation {
        case .compact:
            chat.restoreConversation(nil)
        case .split:
            clearCompactDetail()
            chat.refreshRestoredDetailToolbar()
        }
    }

    private func prepareDestination(_ controller: UIViewController, size: CGSize?) {
        guard let size else { return }
        controller.view.frame.size = size
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
    }

    private func configureCompactConversation(_ id: Conversation.ID, size: CGSize) {
        compactDetailPane.navigationItem.setConversationTitle(
            messageSession.conversation(withID: id)?.title
        ) { [weak self] name in
            self?.showCompactContact(named: name)
        }
        if usesInspector(for: size) { installCompactInspector() }
        compactMessages.showConversation(id)
    }

    // Keep the same navigation bar and live split for the whole conversation. Installing
    // the split on the first tap makes UIKit lay out the inspector as its initial state.
    private func installCompactInspector() {
        guard let name = compactDetailPane.navigationItem.title else { return }
        compactInspector = CompactContactInspectorViewController(
            conversation: compactDetailPane, messages: compactMessages, name: name
        ) { [weak self] in self?.requestContentLayoutUpdate() }
    }

    private func releaseCompactInspector() {
        compactInspector?.releaseConversation()
        compactInspector = nil
    }

    private func showCompactContact(named name: String, animated: Bool = true) {
        let pane = compactDetailPane
        guard topViewController === compactDetailDestination, pane.presentedViewController == nil else { return }
        if let compactInspector {
            compactInspector.toggleContact()
            return
        }
        let contact = ContactDetailViewController(name: name) { [weak pane] in
            pane?.dismiss(animated: true)
        }
        let navigation = UINavigationController(rootViewController: contact)
        navigation.modalPresentationStyle = .pageSheet
        pane.present(navigation, animated: animated)
        if !animated { navigation.view.layoutIfNeeded() }
    }

    private func openCompactConversation(_ id: Conversation.ID) {
        guard usesCompactStack, compactList.selectedConversationID == id else { return }
        if let coordinator = transitionCoordinator,
           coordinator.animate(alongsideTransition: nil, completion: { [weak self] _ in
               DispatchQueue.main.async { self?.openCompactConversation(id) }
           }) {
            return
        }
        compactList.clearSelection()
        guard topViewController === compactListPane else { return }
        configureCompactConversation(id, size: view.bounds.size)
        pushViewController(compactDetailDestination, animated: true)
        updateCompactTabBar(animated: false)
    }

    // hidesBottomBarWhenPushed restores the bar while a swipe back is still in progress.
    private func updateCompactTabBar(animated: Bool) {
        guard usesCompactStack else { return }
        tabBarController?.setTabBarHidden(topViewController !== compactListPane, animated: animated)
    }

    func navigationController(
        _ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool
    ) {
        (navigationBar as? ChatNavigationBar)?.passesThroughBackground = !usesCompactStack || viewController === compactInspector
    }

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        if viewController === compactListPane, compactInspector != nil {
            releaseCompactInspector()
            requestContentLayoutUpdate()
        }
        // The bar stays hidden when restored before the transition has been torn down.
        DispatchQueue.main.async { [weak self] in
            self?.updateCompactTabBar(animated: animated)
        }
    }

    func tabBarController(
        _ tabBarController: UITabBarController,
        sidebarAvailabilityDidChange sidebar: UITabBarController.Sidebar
    ) {
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    func tabBarController(
        _ tabBarController: UITabBarController,
        sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar,
        animator: any UITabBarController.Sidebar.Animating
    ) {
        AppInstrumentation.shared.event("sidebar.visibilityCallback", input: [
            "rotating": "\(rotation != nil)", "compact": "\(usesCompactStack)",
            "hidden": "\(sidebar.isHidden)", "placement": "\(sidebar.preferredPlacement)"
        ])
        // UIKit can re-present the sidebar while adapting the same split to a new orientation.
        // That is a layout change, not the user's request to deselect the conversation.
        if tabBarController.selectedViewController === self, rotation == nil,
           !usesCompactStack, sidebar.preferredPlacement == .sidebar {
            chat.sidebarVisibilityWillChange(sidebar, animator: animator)
        }
    }
}

#Preview("Chat Tab") {
    let tabs = ConversationTabBarController.makeDefault()
    tabs.selectedTab = tabs.tabs.first { $0.identifier == "chat" }
    return tabs
}
