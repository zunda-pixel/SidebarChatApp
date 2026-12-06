import UIKit
import UIKitCorePrivate

final class ChatTabViewController: UINavigationController, UITabBarController.Sidebar.Delegate,
    UINavigationControllerDelegate
{
    private let chat = ChatSplitViewController()
    private lazy var compactList = ChatListViewController(searchAtTop: true, messageSession: chat.messageSession)
    private let compactMessages = ChatMessagesViewController()
    private lazy var compactListPane = ChatInputPane(content: compactList)
    private lazy var compactDetailPane = ChatInputPane(content: compactMessages, inputBar: compactMessages.composer)
    private var usesCompactStack = false
    private var placementUpdatePending = false
    private var rotation: UUID?
    private var hostingSidebarButtonPreference: Bool?

    var splitChat: ChatSplitViewController { chat }
    var compactState: (usesCompactStack: Bool, title: String?) {
        (usesCompactStack, viewControllers.contains(compactDetailPane) ? compactDetailPane.navigationItem.title : nil)
    }

    var hasSelectedSplitConversation: Bool {
        !usesCompactStack && chat.selectedConversation != nil
    }

    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        tabBarController?.sidebar.isAvailable == true ? .disabled : .automatic
    }

    init() {
        super.init(nibName: nil, bundle: nil)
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
        compactMessages.sizesBubblesToView = true
        compactDetailPane.navigationItem.backButtonDisplayMode = .minimal
        compactMessages.messageSession = chat.messageSession
        compactMessages.onOpenMeetingPlace = { [weak self] in
            guard let self, topViewController === compactDetailPane, transitionCoordinator == nil else { return }
            let destination = MeetingPlaceViewController()
            pushViewController(destination, animated: true)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateTabPlacement()
        tabBarController?.sidebar.delegate = self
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
        super.viewWillTransition(to: size, with: coordinator)
        let transition = UUID()
        rotation = transition
        if !coordinator.animate(alongsideTransition: nil, completion: { [weak self] _ in
            guard let self, rotation == transition else { return }
            rotation = nil
            requestTabPlacementUpdate()
        }) {
            rotation = nil
            requestTabPlacementUpdate()
        }
    }

    func requestTabPlacementUpdate() {
        DispatchQueue.main.async { [weak self] in self?.updateTabPlacement() }
    }

    private func updateTabPlacement() {
        guard rotation == nil else { return }
        guard let sidebar = tabBarController?.sidebar else { return }
        let compact = sidebar.preferredPlacement == .tabBar
        guard compact != usesCompactStack else { return }
        if let coordinator = transitionCoordinator, !placementUpdatePending {
            placementUpdatePending = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.placementUpdatePending = false
                    self.updateTabPlacement()
                }
            }
            if placementUpdatePending { return }
        }
        guard !placementUpdatePending else { return }

        applyTabPlacement(compact, conversation: currentConversation, scrollPosition: currentScrollPosition)
    }

    private var currentConversation: Conversation.ID? {
        usesCompactStack
            ? (viewControllers.contains(compactDetailPane) ? compactMessages.conversationID : nil)
            : chat.selectedConversation
    }

    private var currentScrollPosition: ChatMessagesViewController.ScrollPosition? {
        usesCompactStack ? compactMessages.scrollPosition() : chat.messageScrollPosition
    }

    func prepareDetailRotation(to placement: UITabBarController.Sidebar.Placement, size: CGSize) -> (() -> Void)? {
        let compact = placement == .tabBar
        guard compact != usesCompactStack, let conversation = currentConversation else { return nil }
        let position = currentScrollPosition
        return { [weak self] in
            self?.applyTabPlacement(compact, conversation: conversation, scrollPosition: position, destinationSize: size)
        }
    }

    private func applyTabPlacement(
        _ compact: Bool, conversation: Conversation.ID?,
        scrollPosition: ChatMessagesViewController.ScrollPosition?,
        destinationSize: CGSize? = nil
    ) {
        guard compact != usesCompactStack, let sidebar = tabBarController?.sidebar else { return }
        usesCompactStack = compact
        if compact {
            compactList.setSearchText(chat.searchText)
            if destinationSize == nil { chat.restoreConversation(nil) }
            if let conversation {
                configureCompactConversation(conversation)
                compactMessages.restoreScrollPosition(scrollPosition)
                prepareDestination(compactDetailPane, size: destinationSize)
                setViewControllers([compactListPane, compactDetailPane], animated: false)
            } else {
                setViewControllers([compactListPane], animated: false)
            }
            updateCompactTabBar(animated: false)
        } else {
            chat.setSearchText(compactList.searchText)
            compactList.clearSelection()
            if destinationSize == nil { compactMessages.showConversation(nil) }
            chat.restoreConversation(conversation, scrollPosition: scrollPosition)
            prepareDestination(chat, size: destinationSize)
            setViewControllers([chat], animated: false)
            tabBarController?.setTabBarHidden(false, animated: false)
            sidebar.preferredLayout = conversation == nil ? .tile : .overlap
            if conversation != nil {
                sidebar.isHidden = true
                if destinationSize == nil { chat.refreshRestoredDetailToolbar() }
            }
        }
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    func finishDetailRotation() {
        // Keep the outgoing messages available for the duration of the rotation.
        if usesCompactStack {
            chat.restoreConversation(nil)
        } else {
            compactMessages.showConversation(nil)
            chat.refreshRestoredDetailToolbar()
        }
    }

    private func prepareDestination(_ controller: UIViewController, size: CGSize?) {
        guard let size else { return }
        controller.view.frame.size = size
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
    }

    private func configureCompactConversation(_ id: Conversation.ID) {
        compactDetailPane.navigationItem.setConversationTitle(
            chat.messageSession.conversation(withID: id)?.title
        ) { [weak self] name in
            self?.showCompactContact(named: name)
        }
        compactMessages.showConversation(id)
    }

    /// With bottom tabs, the contact slides up in a sheet over the conversation.
    private func showCompactContact(named name: String) {
        let pane = compactDetailPane
        guard topViewController === pane, pane.presentedViewController == nil else { return }
        let contact = ContactDetailViewController(name: name) { [weak pane] in
            pane?.dismiss(animated: true)
        }
        let navigation = UINavigationController(rootViewController: contact)
        navigation.modalPresentationStyle = .pageSheet
        pane.present(navigation, animated: true)
    }

    private func openCompactConversation(_ id: Conversation.ID) {
        guard usesCompactStack, compactList.selectedConversationID == id else { return }
        if let coordinator = transitionCoordinator,
           coordinator.animate(alongsideTransition: nil, completion: { [weak self] _ in
               DispatchQueue.main.async { self?.openCompactConversation(id) }
           }) {
            return
        }
        guard topViewController === compactListPane else {
            compactList.clearSelection()
            return
        }
        compactList.clearSelection()
        configureCompactConversation(id)
        pushViewController(compactDetailPane, animated: true)
        updateCompactTabBar(animated: false)
    }

    // hidesBottomBarWhenPushed restores the bar while a swipe back is still in progress.
    private func updateCompactTabBar(animated: Bool) {
        guard usesCompactStack else { return }
        tabBarController?.setTabBarHidden(topViewController !== compactListPane, animated: animated)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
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
        if !usesCompactStack, sidebar.preferredPlacement == .sidebar {
            chat.sidebarVisibilityWillChange(sidebar, animator: animator)
        }
    }
}

#Preview("Chat Tab") {
    let tabs = ConversationTabBarController.makeDefault()
    tabs.selectedTab = tabs.tabs.first { $0.identifier == "chat" }
    return tabs
}
