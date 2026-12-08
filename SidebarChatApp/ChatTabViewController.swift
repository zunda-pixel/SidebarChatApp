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
    private var compactInspector: CompactContactInspectorViewController?
    private var compactDetailDestination: UIViewController { compactInspector ?? compactDetailPane }
    private var usesCompactStack = false
    private var contentLayoutUpdatePending = false
    private var rotation: UUID?
    private var hostingSidebarButtonPreference: Bool?

    var splitChat: ChatSplitViewController { chat }
    var compactState: (usesCompactStack: Bool, title: String?) {
        (usesCompactStack, viewControllers.contains(compactDetailDestination) ? compactDetailPane.navigationItem.title : nil)
    }

    var hasSelectedSplitConversation: Bool {
        !usesCompactStack && chat.selectedConversation != nil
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
        compactMessages.sizesBubblesToView = true
        compactDetailPane.navigationItem.backButtonDisplayMode = .minimal
        compactMessages.messageSession = chat.messageSession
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
        let compact = tabs.sidebar.preferredPlacement == .tabBar
        guard compact != usesCompactStack else { return }
        if let coordinator = transitionCoordinator, !contentLayoutUpdatePending {
            contentLayoutUpdatePending = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.contentLayoutUpdatePending = false
                    self.updateContentLayout()
                }
            }
            if contentLayoutUpdatePending { return }
        }
        guard !contentLayoutUpdatePending else { return }

        applyContentLayout(compact, conversation: currentConversation, scrollPosition: currentScrollPosition)
    }

    private var currentConversation: Conversation.ID? {
        usesCompactStack
            ? (viewControllers.contains(compactDetailDestination) ? compactMessages.conversationID : nil)
            : chat.selectedConversation
    }

    private var currentScrollPosition: ChatMessagesViewController.ScrollPosition? {
        usesCompactStack ? compactMessages.scrollPosition() : chat.messageScrollPosition
    }

    func prepareDetailRotation(compact: Bool, size: CGSize) -> (() -> Void)? {
        guard let conversation = currentConversation else { return nil }
        let position = currentScrollPosition
        let compactContactIsVisible = compactInspector?.isContactVisible == true
            || (compactDetailPane.presentedViewController as? UINavigationController)?
                .topViewController is ContactDetailViewController
        let wantsInspector = min(size.width, size.height) >= 600
        // Keep the same live split while the contact is open on either inner orientation.
        // Replacing it starts a second native inspector presentation during rotation.
        if compactInspector?.isContactVisible == true, wantsInspector { return nil }
        let adaptsCompactContact = compact && (
            (compactInspector != nil && !wantsInspector)
                || (compactContactIsVisible && compactInspector == nil && wantsInspector)
        )
        guard compact != usesCompactStack || adaptsCompactContact else { return nil }
        let contactName = (chat.isContactVisible || compactContactIsVisible)
            ? chat.messageSession.conversation(withID: conversation)?.title : nil
        return { [weak self] in
            guard let self else { return }
            if !compact || adaptsCompactContact, compactContactIsVisible { compactDetailPane.dismiss(animated: false) }
            if adaptsCompactContact, let inspector = compactInspector {
                inspector.releaseConversation()
                compactInspector = nil
            }
            if compact == usesCompactStack, adaptsCompactContact {
                prepareDestination(compactDetailPane, size: size)
                setViewControllers([compactListPane, compactDetailPane], animated: false)
                compactMessages.restoreScrollPosition(position)
            } else {
                applyContentLayout(compact, conversation: conversation, scrollPosition: position, destinationSize: size, contactName: contactName)
            }
            // Install the destination contact before UIKit starts drawing the rotation.
            // Restoring it in the completion leaves the incoming conversation uncovered.
            if let name = contactName {
                // Initial contact content must not inherit the rotation's animation from empty frames.
                UIView.animate(withDuration: 0) {
                    if compact {
                        self.showCompactContact(named: name, animated: false, availableSize: size)
                    }
                }
            }
        }
    }

    private func applyContentLayout(
        _ compact: Bool, conversation: Conversation.ID?,
        scrollPosition: ChatMessagesViewController.ScrollPosition?,
        destinationSize: CGSize? = nil, contactName: String? = nil
    ) {
        guard compact != usesCompactStack, let sidebar = tabBarController?.sidebar else { return }
        usesCompactStack = compact
        (navigationBar as? ChatNavigationBar)?.passesThroughBackground = !compact
        if compact {
            compactList.setSearchText(chat.searchText)
            if destinationSize == nil { chat.restoreConversation(nil) }
            if let conversation {
                configureCompactConversation(conversation)
                compactMessages.restoreScrollPosition(scrollPosition)
                prepareDestination(compactDetailDestination, size: destinationSize)
                setViewControllers([compactListPane, compactDetailDestination], animated: false)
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
            if let contactName {
                UIView.animate(withDuration: 0) { self.chat.restoreContact(named: contactName) }
            }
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
            // UIKit still draws the outgoing portrait split during rotation. Emptying its
            // secondary stack early also removes its inspector from those frames.
            compactInspector?.releaseConversation()
            compactInspector = nil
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
        compactInspector?.closeContact()
        compactDetailPane.navigationItem.setConversationTitle(
            chat.messageSession.conversation(withID: id)?.title
        ) { [weak self] name in
            self?.showCompactContact(named: name)
        }
        compactMessages.showConversation(id)
    }

    /// Wide portrait uses native inspector columns; narrow displays retain the sheet.
    private func showCompactContact(named name: String, animated: Bool = true, availableSize: CGSize? = nil) {
        let pane = compactDetailPane
        guard topViewController === compactDetailDestination, pane.presentedViewController == nil else { return }
        let size = availableSize ?? view.bounds.size
        if min(size.width, size.height) >= 600 {
            if compactInspector == nil {
                let position = compactMessages.scrollPosition()
                setViewControllers([compactListPane], animated: false)
                let inspector = CompactContactInspectorViewController(conversation: pane, messages: compactMessages) { [weak self] inspector in
                    self?.finishCompactContact(inspector)
                }
                compactInspector = inspector
                prepareDestination(inspector, size: availableSize ?? size)
                if !animated { inspector.toggleContact(named: name) }
                setViewControllers([compactListPane, inspector], animated: false)
                prepareDestination(inspector, size: availableSize)
                inspector.view.layoutIfNeeded()
                compactMessages.restoreScrollPosition(position)
                compactMessages.view.layoutIfNeeded()
            }
            if animated { compactInspector?.toggleContact(named: name) }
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

    private func finishCompactContact(_ inspector: CompactContactInspectorViewController) {
        guard compactInspector === inspector, usesCompactStack, !inspector.isContactVisible else { return }
        let position = compactMessages.scrollPosition()
        let stack = inspector.conversationNavigation.viewControllers
        UIView.animate(withDuration: 0) {
            inspector.releaseConversation()
            compactInspector = nil
            setViewControllers([compactListPane] + stack, animated: false)
            view.layoutIfNeeded()
            compactMessages.restoreScrollPosition(position)
            compactMessages.view.layoutIfNeeded()
        }
        requestContentLayoutUpdate()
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
        if viewController === compactListPane, let inspector = compactInspector {
            inspector.releaseConversation()
            compactInspector = nil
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
