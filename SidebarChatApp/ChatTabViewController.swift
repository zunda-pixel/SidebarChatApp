import UIKit
import UIKitCorePrivate

enum ChatPresentation {
    /// On the cover and in wide portrait, selecting a conversation pushes it onto the navigation stack.
    case stack
    case split
}

final class ChatTabViewController: UINavigationController, UITabBarController.Sidebar.Delegate,
    UINavigationControllerDelegate
{
    private let messageSession = ChatMessageSession()
    private lazy var chat = ChatSplitViewController(messageSession: messageSession)
    private lazy var stackList = ChatListViewController(
        presentation: .stack,
        messageSession: messageSession
    )
    private lazy var stackMessages = ChatMessagesViewController(
        presentation: .stack,
        messageSession: messageSession
    )
    private lazy var stackListPane = ChatInputPane(content: stackList)
    private lazy var stackDetailPane = ChatInputPane(content: stackMessages)
    private var stackInspector: StackContactInspectorViewController?
    private var stackDetailDestination: UIViewController { stackInspector ?? stackDetailPane }
    private var presentation = ChatPresentation.split
    private var usesStackNavigation: Bool { presentation == .stack }
    private var isPresentationUpdatePending = false
    private var rotation: UUID?
    private var hostingSidebarButtonPreference: Bool?

    var splitChat: ChatSplitViewController { chat }
    var stackNavigationState: (isActive: Bool, title: String?) {
        (
            usesStackNavigation,
            viewControllers.contains(stackDetailDestination)
                ? stackDetailPane.navigationItem.title
                : nil
        )
    }

    var hasSelectedSplitConversation: Bool {
        !usesStackNavigation && chat.selection.selectedID != nil
    }

    var hasConversationContent: Bool { currentConversationID != nil || chat.hasSelectionSummary }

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
        stackListPane.title = "Conversations"
        // Lead with the title, as the split list does.
        stackListPane.navigationItem.style = .editor
        stackListPane.navigationItem.backButtonDisplayMode = .minimal
        stackList.onConversationSelectionChange = { [weak self] id in
            guard let id else { return }
            self?.pushConversation(id)
        }
        stackDetailPane.navigationItem.backButtonDisplayMode = .minimal
        stackMessages.onMeetingPlaceTap = { [weak self] in
            guard let self,
                  topViewController === stackDetailDestination,
                  transitionCoordinator == nil else { return }
            let navigation = stackInspector?.conversationNavigation ?? self
            navigation.pushViewController(MeetingPlaceViewController(), animated: true)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updatePresentationForTabPlacement()
        tabBarController?.sidebar.delegate = self
        if hasSelectedSplitConversation {
            tabBarController?.sidebar.preferredLayout = chat.conversationSidebarLayout
        }
        if let tabs = tabBarController,
           let configuration = visualStyle(of: tabs)?.configuration,
           configuration.responds(
               to: #selector(
                   setter: TabBarControllerAdaptiveConfiguration.wantsSidebarButtonInHostingNavigationBar
               )
           ) {
            hostingSidebarButtonPreference = configuration.wantsSidebarButtonInHostingNavigationBar
            configuration.wantsSidebarButtonInHostingNavigationBar = false
        }
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let tabs = tabBarController, let hostingSidebarButtonPreference {
            visualStyle(of: tabs)?.configuration?.wantsSidebarButtonInHostingNavigationBar =
                hostingSidebarButtonPreference
            self.hostingSidebarButtonPreference = nil
        }
    }

    override func viewWillTransition(
        to size: CGSize,
        with coordinator: any UIViewControllerTransitionCoordinator
    ) {
        AppInstrumentation.shared.event(
            "navigation.sizeChange",
            input: [
                "from": "\(view.bounds.size)",
                "to": "\(size)",
                "window": "\(view.window?.bounds.size ?? .zero)",
                "transform": "\(coordinator.targetTransform)"
            ]
        )
        // A tiled sidebar also resizes this navigation controller, without rotating its window.
        guard !coordinator.targetTransform.isIdentity else {
            super.viewWillTransition(to: size, with: coordinator)
            schedulePresentationUpdate()
            return
        }
        let transition = UUID()
        rotation = transition
        let keepSidebarClosed = hasConversationContent
            && (tabBarController?.sidebar.preferredPlacement == .tabBar
                || tabBarController?.sidebar.isHidden == true)
        super.viewWillTransition(to: size, with: coordinator)
        let restoreSidebar = { [weak self] in
            guard let self,
                  keepSidebarClosed,
                  let sidebar = tabBarController?.sidebar,
                  sidebar.preferredPlacement == .sidebar else { return }
            sidebar.preferredLayout = chat.conversationSidebarLayout
            sidebar.isHidden = true
        }
        if !coordinator.animate(
            alongsideTransition: { _ in restoreSidebar() },
            completion: { [weak self] _ in
                guard let self, rotation == transition else { return }
                restoreSidebar()
                rotation = nil
                schedulePresentationUpdate()
            }
        ) {
            restoreSidebar()
            rotation = nil
            schedulePresentationUpdate()
        }
    }

    func schedulePresentationUpdate() {
        DispatchQueue.main.async { [weak self] in self?.updatePresentationForTabPlacement() }
    }

    private func updatePresentationForTabPlacement() {
        guard rotation == nil, stackInspector?.isContactVisible != true else { return }
        guard let tabs = tabBarController else { return }
        let target: ChatPresentation = tabs.sidebar.preferredPlacement == .tabBar ? .stack : .split
        guard target != presentation, !isPresentationUpdatePending else { return }
        if let coordinator = transitionCoordinator {
            isPresentationUpdatePending = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isPresentationUpdatePending = false
                    self.updatePresentationForTabPlacement()
                }
            }
            if isPresentationUpdatePending { return }
        }

        applyPresentation(target, state: captureNavigationState())
    }

    private var currentConversationID: Conversation.ID? {
        usesStackNavigation
            ? (viewControllers.contains(stackDetailDestination) ? stackMessages.conversationID : nil)
            : chat.selection.selectedID
    }

    /// Capture the outgoing layout before UIKit changes the placement or the reading position.
    private struct NavigationState {
        let conversation: Conversation.ID?
        let scrollPosition: ChatMessagesViewController.ScrollPosition?
        let search: ConversationSearch
        let contactName: String?
    }

    private func captureNavigationState(includingContact: Bool = false) -> NavigationState {
        let id = currentConversationID
        return NavigationState(
            conversation: id,
            scrollPosition: usesStackNavigation
                ? stackMessages.scrollPosition()
                : chat.messages.scrollPosition(),
            search: usesStackNavigation ? stackList.search : chat.list.search,
            contactName: includingContact
                ? id.flatMap { messageSession.conversation(withID: $0)?.title }
                : nil
        )
    }

    private func canShowInlineContact(for size: CGSize) -> Bool {
        min(size.width, size.height) >= 600
    }

    func prepareNavigationTransition(to target: ChatPresentation, size: CGSize) -> (() -> Void)? {
        let wantsInspector = canShowInlineContact(for: size)
        // Keep the live inspector through inner display rotations while a contact is open.
        if stackInspector?.isContactVisible == true, wantsInspector { return nil }
        let adaptsInspector = target == .stack
            && usesStackNavigation
            && (stackInspector != nil) != wantsInspector
        guard target != presentation || adaptsInspector,
              currentConversationID != nil else { return nil }

        let isStackContactVisible = stackInspector?.isContactVisible == true
            || (stackDetailPane.presentedViewController as? UINavigationController)?
            .topViewController is ContactDetailViewController
        let state = captureNavigationState(
            includingContact: chat.showsContact || isStackContactVisible
        )
        return { [weak self] in
            guard let self else { return }
            if target == .split || adaptsInspector, isStackContactVisible {
                stackDetailPane.dismiss(animated: false)
            }
            if adaptsInspector {
                if wantsInspector {
                    setViewControllers([stackListPane], animated: false)
                    installStackInspector()
                } else {
                    releaseStackInspector()
                }
                installStackDetail(size: size)
                stackMessages.restoreScrollPositionOnNextLayout(state.scrollPosition)
            } else {
                applyPresentation(target, state: state, destinationSize: size)
            }
            // Install the contact before the first rotation frame without animating from empty frames.
            if target == .stack, let name = state.contactName {
                UIView.animate(withDuration: 0) {
                    self.toggleStackContact(
                        named: name,
                        animated: false
                    )
                }
            }
        }
    }

    private func installStackDetail(size: CGSize?) {
        layoutDestination(stackDetailDestination, size: size)
        setViewControllers([stackListPane, stackDetailDestination], animated: false)
    }

    private func applyPresentation(
        _ target: ChatPresentation,
        state: NavigationState,
        destinationSize: CGSize? = nil
    ) {
        guard target != presentation, let sidebar = tabBarController?.sidebar else { return }
        presentation = target
        (navigationBar as? ChatNavigationBar)?.passesThroughBackground = target == .split
        switch target {
        case .stack:
            stackList.search = state.search
            if destinationSize == nil { chat.restoreConversation(nil) }
            if let conversation = state.conversation {
                configureStackConversation(conversation, size: destinationSize ?? view.bounds.size)
                stackMessages.restoreScrollPositionOnNextLayout(state.scrollPosition)
                installStackDetail(size: destinationSize)
            } else {
                setViewControllers([stackListPane], animated: false)
            }
            updateTabBarForStack(animated: false)
        case .split:
            chat.list.search = state.search
            stackList.setSelectedConversation(nil)
            if destinationSize == nil { clearStackDetail() }
            chat.restoreConversation(state.conversation, scrollPosition: state.scrollPosition)
            layoutDestination(chat, size: destinationSize)
            if let name = state.contactName {
                UIView.animate(withDuration: 0) { self.chat.showContact(named: name) }
            }
            setViewControllers([chat], animated: false)
            if traitCollection.userInterfaceIdiom != .pad {
                tabBarController?.setTabBarHidden(false, animated: false)
            }
            sidebar.preferredLayout = state.conversation == nil ? .tile : chat.conversationSidebarLayout
            if state.conversation != nil {
                sidebar.isHidden = true
                if destinationSize == nil { chat.refreshRestoredDetailToolbar() }
            }
        }
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    private func clearStackDetail() {
        releaseStackInspector()
        stackMessages.showConversation(nil)
    }

    func finishNavigationTransition() {
        // UIKit draws the outgoing messages and inspector until the rotation completes.
        switch presentation {
        case .stack:
            chat.restoreConversation(nil)
        case .split:
            clearStackDetail()
            chat.refreshRestoredDetailToolbar()
        }
    }

    private func layoutDestination(_ controller: UIViewController, size: CGSize?) {
        guard let size else { return }
        controller.view.frame.size = size
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
    }

    private func configureStackConversation(_ id: Conversation.ID, size: CGSize) {
        stackDetailPane.navigationItem.setConversationTitle(
            messageSession.conversation(withID: id)?.title
        ) { [weak self] name in
            self?.toggleStackContact(named: name)
        }
        if canShowInlineContact(for: size) { installStackInspector() }
        stackMessages.showConversation(id)
    }

    // Keep the same navigation bar and live split for the whole conversation. Installing
    // the split on the first tap makes UIKit lay out the inspector as its initial state.
    private func installStackInspector() {
        guard let name = stackDetailPane.navigationItem.title else { return }
        stackInspector = StackContactInspectorViewController(
            conversation: stackDetailPane,
            messages: stackMessages,
            name: name
        ) { [weak self] in self?.schedulePresentationUpdate() }
    }

    private func releaseStackInspector() {
        stackInspector?.releaseConversation()
        stackInspector = nil
    }

    private func toggleStackContact(named name: String, animated: Bool = true) {
        let pane = stackDetailPane
        guard topViewController === stackDetailDestination,
              pane.presentedViewController == nil else { return }
        if let stackInspector {
            stackInspector.toggleContact()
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

    private func pushConversation(_ id: Conversation.ID) {
        guard usesStackNavigation, stackList.selectedConversationID == id else { return }
        if let coordinator = transitionCoordinator,
           coordinator.animate(
               alongsideTransition: nil,
               completion: { [weak self] _ in
                   DispatchQueue.main.async { self?.pushConversation(id) }
               }
           ) {
            return
        }
        stackList.setSelectedConversation(nil)
        guard topViewController === stackListPane else { return }
        configureStackConversation(id, size: view.bounds.size)
        pushViewController(stackDetailDestination, animated: true)
        updateTabBarForStack(animated: false)
    }

    // hidesBottomBarWhenPushed restores the bar while a swipe back is still in progress.
    private func updateTabBarForStack(animated: Bool) {
        guard usesStackNavigation else { return }
        tabBarController?.setTabBarHidden(topViewController !== stackListPane, animated: animated)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        (navigationBar as? ChatNavigationBar)?.passesThroughBackground = !usesStackNavigation
            || viewController === stackInspector
    }

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        if viewController === stackListPane, stackInspector != nil {
            releaseStackInspector()
            schedulePresentationUpdate()
        }
        // The bar stays hidden when restored before the transition has been torn down.
        DispatchQueue.main.async { [weak self] in
            self?.updateTabBarForStack(animated: animated)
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
        AppInstrumentation.shared.event(
            "sidebar.visibilityCallback",
            input: [
                "rotating": "\(rotation != nil)",
                "compact": "\(usesStackNavigation)",
                "hidden": "\(sidebar.isHidden)",
                "placement": "\(sidebar.preferredPlacement)"
            ]
        )
        // UIKit can re-present the sidebar while adapting the same split to a new orientation.
        // That is a layout change, not the user's request to deselect the conversation.
        if tabBarController.selectedViewController === self,
           rotation == nil,
           !usesStackNavigation,
           sidebar.preferredPlacement == .sidebar {
            chat.sidebarVisibilityWillChange(sidebar, animator: animator)
        }
    }
}

#Preview("Chat Tab") {
    let tabs = ConversationTabBarController.makeDefault()
    tabs.selectedTab = tabs.tabs.first { $0.identifier == AppTab.chat.rawValue }
    return tabs
}
