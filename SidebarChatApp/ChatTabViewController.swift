import UIKit
import UIKitCorePrivate

final class ChatTabViewController: UINavigationController, UITabBarController.Sidebar.Delegate {
    private let chat = ChatSplitViewController()
    private lazy var compactList = ChatListViewController(searchAtTop: true, messageSession: chat.messageSession)
    private let compactMessages = ChatMessagesViewController()
    private lazy var compactListPane = ChatInputPane(content: compactList, inputBar: compactList.searchField, placement: .top)
    private lazy var compactDetailPane = ChatInputPane(content: compactMessages, inputBar: compactMessages.composer)
    private var usesCompactStack = false
    private var placementUpdatePending = false
    private var rotation: UUID?
    private var hostingSidebarButtonPreference: Bool?

    var hasSelectedSplitConversation: Bool {
        !usesCompactStack && chat.selectedConversation != nil
    }

    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        tabBarController?.sidebar.isAvailable == true ? .disabled : .automatic
    }

    init() {
        super.init(nibName: nil, bundle: nil)
        setViewControllers([chat], animated: false)
        compactListPane.title = "Conversations"
        compactListPane.navigationItem.backButtonDisplayMode = .minimal
        compactList.onSelectionChange = { [weak self] title in
            guard let self, let title, topViewController === compactListPane, transitionCoordinator == nil else { return }
            compactList.clearSelection()
            configureCompactConversation(title)
            pushViewController(compactDetailPane, animated: true)
        }
        compactMessages.sizesBubblesToView = true
        compactDetailPane.navigationItem.backButtonDisplayMode = .minimal
        compactDetailPane.hidesBottomBarWhenPushed = true
        compactMessages.messageSession = chat.messageSession
        compactMessages.onOpenMeetingPlace = { [weak self] in
            guard let self, topViewController === compactDetailPane, transitionCoordinator == nil else { return }
            let destination = MeetingPlaceViewController()
            destination.hidesBottomBarWhenPushed = true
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

        let conversation = usesCompactStack
            ? (viewControllers.contains(compactDetailPane) ? compactDetailPane.title : nil)
            : chat.selectedConversation
        let scrollPosition = usesCompactStack ? compactMessages.scrollPosition() : chat.messageScrollPosition
        usesCompactStack = compact
        if compact {
            compactList.setSearchText(chat.searchText)
            chat.restoreConversation(nil)
            if let conversation {
                configureCompactConversation(conversation)
                compactMessages.restoreScrollPosition(scrollPosition)
                setViewControllers([compactListPane, compactDetailPane], animated: false)
            } else {
                setViewControllers([compactListPane], animated: false)
            }
        } else {
            chat.setSearchText(compactList.searchText)
            compactMessages.showConversation(nil)
            chat.restoreConversation(conversation, scrollPosition: scrollPosition)
            setViewControllers([chat], animated: false)
            tabBarController?.setTabBarHidden(false, animated: false)
            sidebar.preferredLayout = conversation == nil ? .tile : .overlap
            if conversation != nil {
                sidebar.isHidden = true
                chat.refreshRestoredDetailToolbar()
            }
        }
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    private func configureCompactConversation(_ title: String) {
        compactDetailPane.title = title
        compactMessages.showConversation(title)
    }

    func tabBarController(
        _ tabBarController: UITabBarController, sidebarAvailabilityDidChange sidebar: UITabBarController.Sidebar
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
