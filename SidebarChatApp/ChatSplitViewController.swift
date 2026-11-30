import UIKit
import UIKitCorePrivate

final class ChatTabViewController: UINavigationController, UITabBarController.Sidebar.Delegate {
    private let chat = ChatSplitViewController()
    private let compactList = ChatListViewController(searchAtTop: true)
    private let compactMessages = ChatMessagesViewController()
    private lazy var compactListPane = ChatInputPane(content: compactList, inputBar: compactList.searchField, placement: .top)
    private lazy var compactDetailPane = ChatInputPane(content: compactMessages, inputBar: compactMessages.composer)
    private var usesCompactStack = false
    private var placementUpdatePending = false
    private var rotation: UUID?
    private var hostingSidebarButtonPreference: Bool?

    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        tabBarController?.sidebar.isAvailable == true ? .disabled : .automatic
    }

    init() {
        super.init(nibName: nil, bundle: nil)
        setViewControllers([chat], animated: false)
        compactListPane.title = "会話一覧"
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
            let destination = makeMeetingPlace()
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
        usesCompactStack = compact
        if compact {
            compactList.setSearchText(chat.searchText)
            chat.restoreConversation(nil)
            if let conversation {
                configureCompactConversation(conversation)
                setViewControllers([compactListPane, compactDetailPane], animated: false)
            } else {
                setViewControllers([compactListPane], animated: false)
            }
        } else {
            chat.setSearchText(compactList.searchText)
            compactMessages.showConversation(nil)
            chat.restoreConversation(conversation)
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

private let conversationPaneBackground = UIColor { traits in
    let baseTraits = UITraitCollection(traitsFrom: [
        traits,
        UITraitCollection(userInterfaceLevel: .base)
    ])
    return UIColor.systemBackground.resolvedColor(with: baseTraits)
}

private final class ChatDetailNavigationController: UINavigationController {
    func layoutTitle() {
        view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()
    }
}

final class ChatSplitViewController: UIViewController, UINavigationControllerDelegate {
    private let split = UISplitViewController(style: .doubleColumn)
    private let listColumn = UIViewController()
    private let listTitle = "会話一覧"
    private var detailTitle: String?
    private let separator = UIView()
    private let list = ChatListViewController()
    private let edgeScrollIndicator = ChatEdgeScrollIndicator()
    private let messages = ChatMessagesViewController()

    var messageSession: ChatMessageSession { messages.messageSession }
    var searchText: String { list.searchText }

    func setSearchText(_ text: String) {
        list.setSearchText(text)
    }
    private let detail = UIViewController()
    private var detailNavigation: ChatDetailNavigationController?
    private var titleAlignmentLink: CADisplayLink?
    private weak var titleAlignmentControl: UIView?
    private var alignsOutgoingTitle = false
    private var titleAlignmentTransform = CATransform3DIdentity
    private var detailIsExpanded = false
    private var detailSizeTransition: UUID?
    private lazy var splitLeading = split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor)
    private lazy var splitTrailing = split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
    private lazy var listTrailing = list.view.trailingAnchor.constraint(equalTo: listColumn.view.trailingAnchor)
    private let listFraction: CGFloat = 0.42
    private lazy var detailSizeButton = UIBarButtonItem(
        image: nil,
        primaryAction: UIAction { [weak self] _ in self?.toggleDetailSize() }
    )
    private var conversationIsSelected = false
    private var pendingConversation: String?
    private var sidebarTransition: UUID?
    private var separatorPosition: NSLayoutConstraint?
    private var hasAppeared = false
    private var allowsSidebarButtonOverride = false
    private var nativeSidebarAction: (item: UIBarButtonItem, action: UIAction?)?
    private lazy var openTiledSidebarAction = UIAction { [weak self] _ in
        self?.openTiledSidebar()
    }
    private lazy var transitionControl = ConversationTransitionControl(chat: self)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.clipsToBounds = true
        listColumn.view.backgroundColor = conversationPaneBackground
        listColumn.navigationItem.title = listTitle
        listColumn.navigationItem.style = .editor
        detail.navigationItem.style = .editor
        detail.navigationItem.titleAlignment = .leading

        split.preferredSplitBehavior = .tile
        split.preferredDisplayMode = .oneBesideSecondary
        split.displayModeButtonVisibility = .never
        split.presentsWithGesture = false
        split.preferredPrimaryColumnWidthFraction = 1
        split.minimumSecondaryColumnWidth = 0
        split.minimumPrimaryColumnWidth = 0
        split.maximumPrimaryColumnWidth = .greatestFiniteMagnitude
        split.traitOverrides.horizontalSizeClass = .regular
        if split.responds(to: #selector(UISplitViewController._setShowsSeparators(_:))) {
            split._setShowsSeparators(false)
        }
        let primary = UINavigationController(rootViewController: listColumn)
        split.setViewController(primary, for: .primary)

        configureDetail()
        let secondary = ChatDetailNavigationController(rootViewController: detail)
        secondary.delegate = self
        detailNavigation = secondary
        split.setViewController(secondary, for: .secondary)

        addChild(split)
        split.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(split.view)
        NSLayoutConstraint.activate([
            splitLeading,
            splitTrailing,
            split.view.topAnchor.constraint(equalTo: view.topAnchor),
            split.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        split.didMove(toParent: self)
        listColumn.addChild(list)
        list.view.translatesAutoresizingMaskIntoConstraints = false
        listColumn.view.addSubview(list.view)
        NSLayoutConstraint.activate([
            list.view.leadingAnchor.constraint(equalTo: listColumn.view.leadingAnchor),
            listTrailing,
            list.view.topAnchor.constraint(equalTo: listColumn.view.topAnchor)
        ])
        let listHost = listColumn.view!
        let searchField = list.searchField
        addChatInputBar(searchField, to: listHost, leadingInset: 20, minimumHeight: 48)
        let placeholderColor = UIColor { traits in
            if traits.userInterfaceStyle == .dark || traits.accessibilityContrast == .high {
                return .secondaryLabel
            }
            return UIColor(red: 133.0 / 255, green: 138.0 / 255, blue: 148.0 / 255, alpha: 1)
        }
        searchField.attributedPlaceholder = NSAttributedString(
            string: searchField.placeholder ?? "",
            attributes: [.foregroundColor: placeholderColor]
        )
        positionBottomInput(searchField, in: listHost, over: list.view, bottomInset: 24, tracking: searchField)
        list.didMove(toParent: listColumn)

        separator.backgroundColor = .opaqueSeparator
        separator.isUserInteractionEnabled = false
        separator.isHidden = true
        separator.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(separator)
        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalToConstant: 1),
            separator.topAnchor.constraint(equalTo: view.topAnchor),
            separator.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        list.onScroll = { [weak self] in
            guard let self, !conversationIsSelected else { return }
            updateScrollIndicator(show: true)
        }
        messages.onScroll = { [weak self] in
            guard let self, conversationIsSelected, detailNavigation?.topViewController === detail else { return }
            updateScrollIndicator(show: true)
        }

        list.onSelectionChange = { [weak self] title in
            if let title {
                self?.selectConversation(title)
            } else {
                self?.closeConversation()
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        allowsSidebarButtonOverride = true
        updateNavigationTitles()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        allowsSidebarButtonOverride = false
        updateNavigationTitles()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let window = view.window {
            transitionControl.frame = window.bounds
            transitionControl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.addSubview(transitionControl)
        }
        updateScrollIndicator()
        guard let sidebar = tabBarController?.sidebar else { return }
        if !hasAppeared && sidebar.preferredPlacement != .tabBar {
            sidebar.isHidden = true
        }
        hasAppeared = true
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopTitleAlignment()
        transitionControl.removeFromSuperview()
        edgeScrollIndicator.detach()
    }

    fileprivate func conversationRowDuringTransition(at point: CGPoint, in window: UIWindow) -> IndexPath? {
        guard sidebarTransition != nil, let sidebar = tabBarController?.sidebar,
              sidebar.preferredLayout == .tile else { return nil }

        let listLayer = list.view.layer.presentation() ?? list.view.layer
        let windowLayer = window.layer.presentation() ?? window.layer
        let location = listLayer.convert(point, from: windowLayer)
        guard listLayer.bounds.contains(location), let row = list.collectionView.indexPathForItem(at: location),
              !sidebar.isHidden || row == list.selectedRow else { return nil }
        return row
    }

    fileprivate func toggleConversationSelection(at row: IndexPath) {
        list.toggleSelection(at: row)
    }

    fileprivate func sidebarVisibilityWillChange(
        _ sidebar: UITabBarController.Sidebar, animator: any UITabBarController.Sidebar.Animating
    ) {
        let transition = UUID()
        sidebarTransition = transition
        animator.addAnimations { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            if sidebar.isHidden {
                showPendingConversation()
            } else if sidebar.preferredLayout == .tile {
                clearConversation()
                if detailTitle != nil {
                    startTitleAlignment(outgoing: true)
                }
            }
            view.layoutIfNeeded()
            detailNavigation?.layoutTitle()
        }
        animator.addCompletion { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            sidebarTransition = nil
            if sidebar.isHidden {
                showPendingConversation()
                sidebar.preferredLayout = conversationIsSelected ? .overlap : .tile
            }
            if !conversationIsSelected {
                hideDetail()
            }
            stopTitleAlignment()
            updateNavigationTitles()
        }
    }

    private func showPendingConversation() {
        guard let title = pendingConversation else { return }
        pendingConversation = nil
        showConversation(title)
    }

    private func updateScrollIndicator(show: Bool = false) {
        let visible = conversationIsSelected ? messages.collectionView : list.collectionView
        let other = conversationIsSelected ? list.collectionView : messages.collectionView
        other?.showsVerticalScrollIndicator = true
        if let visible {
            edgeScrollIndicator.update(visible, show: show)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The outer navigation bar owns the header in both sidebar positions.
        let usesOuterNavigationBar = tabBarController?.sidebar.isAvailable == true
        let topInset = usesOuterNavigationBar ? -(navigationController?.navigationBar.bounds.height ?? 0) : 0
        if additionalSafeAreaInsets.top != topInset {
            additionalSafeAreaInsets.top = topInset
        }
        updateNavigationTitles()
        updateColumnGeometry()
        alignSeparator()
        updateScrollIndicator()
    }

    private func updateNavigationTitles() {
        let group = tabBarController.flatMap { tabs in
            allowsSidebarButtonOverride && tabs.sidebar.isAvailable && tabs.sidebar.isHidden
                ? sidebarToggleBarButtonItemGroup(for: tabs)
                : nil
        }
        if listColumn.navigationItem.leadingItemGroups.first !== group {
            // UIKit shares the standard button with other navigation bars.
            if let original = nativeSidebarAction {
                original.item.primaryAction = original.action
            }
            nativeSidebarAction = nil
            if let item = group?.barButtonItems.first {
                nativeSidebarAction = (item, item.primaryAction)
                item.primaryAction = openTiledSidebarAction
            }
            listColumn.navigationItem.leadingItemGroups = group.map { [$0] } ?? []
        }
        if detail.navigationItem.title != detailTitle {
            detail.navigationItem.title = detailTitle
        }
    }

    private var fullWidth: CGFloat { view.window?.bounds.width ?? view.bounds.width }

    private var splitDetailWidth: CGFloat {
        max(0, fullWidth - fullWidth * listFraction - view.safeAreaInsets.right)
    }

    private func updateColumnGeometry() {
        let listWidth = fullWidth * listFraction
        let toolbarInset = view.safeAreaInsets.right
        messages.setVerticalToolbarVisible(toolbarInset > 0 && tabBarController?.sidebar.isAvailable == true)
        // In the list-only layout the row already ends at the toolbar inset.
        list.separatorsReachTrailingEdge = !conversationIsSelected && toolbarInset > 0
        let detailWidth = splitDetailWidth
        if detailSizeTransition == nil {
            messages.updatePaneWidth(detailIsExpanded ? fullWidth - toolbarInset : detailWidth)
        }
        // Keep the settled detail column beyond the screen while reserving space beside the list.
        if split.minimumSecondaryColumnWidth != detailWidth {
            split.minimumSecondaryColumnWidth = detailWidth
        }
        let outgoingInset = !conversationIsSelected && detailTitle != nil ? toolbarInset : 0
        let trailing = conversationIsSelected ? 0 : detailWidth + outgoingInset
        let primary = conversationIsSelected ? listWidth : max(0, view.bounds.width - toolbarInset + outgoingInset)
        let listInset = -outgoingInset
        if listTrailing.constant != listInset {
            listTrailing.constant = listInset
        }
        if splitTrailing.constant != trailing {
            splitTrailing.constant = trailing
        }
        let minimumPrimary = conversationIsSelected ? 0 : primary
        if split.minimumPrimaryColumnWidth != minimumPrimary {
            split.minimumPrimaryColumnWidth = minimumPrimary
        }
        if split.preferredPrimaryColumnWidth != primary {
            split.preferredPrimaryColumnWidth = primary
        }
        // UIKit can clamp the primary column below the preferred width.
        let leading = detailIsExpanded ? -split.primaryColumnWidth : 0
        if splitLeading.constant != leading {
            splitLeading.constant = leading
        }
    }

    private func alignSeparator() {
        guard list.view.isDescendant(of: view),
              separatorPosition?.isActive != true else { return }

        let position = separator.centerXAnchor.constraint(equalTo: list.view.trailingAnchor)
        position.isActive = true
        separatorPosition = position
        view.bringSubviewToFront(separator)
    }

    private func selectConversation(_ title: String) {
        if let sidebar = tabBarController?.sidebar,
           sidebarTransition != nil, !sidebar.isHidden, sidebar.preferredLayout == .tile {
            // Resolve the list-only geometry before UIKit reverses the sidebar.
            detailTitle = nil
            updateColumnGeometry()
            view.layoutIfNeeded()
        }
        let isNewConversation = detailTitle != title
        detailTitle = title
        detail.navigationItem.title = title
        messages.showConversation(title)
        if isNewConversation {
            detailNavigation?.popToRootViewController(animated: conversationIsSelected && sidebarTransition == nil)
        }
        if !conversationIsSelected {
            if separator.isHidden {
                separator.alpha = 1
            }
            // Lay out the native title while the already-sized detail column is still offscreen.
            detailNavigation?.layoutTitle()
            startTitleAlignment()
        }
        if let sidebar = tabBarController?.sidebar, sidebar.preferredPlacement != .tabBar,
           sidebarTransition != nil || !sidebar.isHidden {
            pendingConversation = title
            if !sidebar.isHidden {
                sidebar.isHidden = true
            }
            return
        }
        guard !conversationIsSelected else {
            showConversation(title)
            return
        }
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            self.showConversation(title)
            self.view.layoutIfNeeded()
            self.detailNavigation?.layoutTitle()
        } completion: { [weak self] _ in
            self?.stopTitleAlignment()
        }
    }

    private func startTitleAlignment(outgoing: Bool = false) {
        alignsOutgoingTitle = outgoing
        guard titleAlignmentLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(correctNativeTitle(_:)))
        titleAlignmentLink = link
        link.add(to: .main, forMode: .common)
    }

    private func stopTitleAlignment() {
        titleAlignmentLink?.invalidate()
        titleAlignmentLink = nil
        if let control = titleAlignmentControl {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            control.layer.sublayerTransform = titleAlignmentTransform
            CATransaction.commit()
        }
        titleAlignmentControl = nil
    }

    @objc private func correctNativeTitle(_ link: CADisplayLink) {
        // UIKit animates the title inset separately from the panes.
        // Correct only the title rendering using the current onscreen positions.
        guard let bar = detailNavigation?.navigationBar, let window = view.window else { return }
        if titleAlignmentControl == nil {
            guard let control = navigationBarTitleControl(in: bar) else { return }
            titleAlignmentControl = control
            titleAlignmentTransform = control.layer.sublayerTransform
        }
        guard let control = titleAlignmentControl,
              let titleLayer = control.layer.presentation(),
              let paneLayer = (alignsOutgoingTitle ? listColumn.view : list.view).layer.presentation(),
              let windowLayer = window.layer.presentation() else { return }
        let titleX = titleLayer.convert(titleLayer.bounds.origin, to: windowLayer).x
        let paneX = paneLayer.convert(CGPoint(x: paneLayer.bounds.maxX, y: paneLayer.bounds.minY), to: windowLayer).x
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        control.layer.sublayerTransform = CATransform3DTranslate(titleAlignmentTransform, paneX + 20 - titleX, 0, 0)
        CATransaction.commit()
    }

    private func showConversation(_ title: String) {
        detailTitle = title
        messages.showConversation(title)
        conversationIsSelected = true
        if sidebarTransition == nil {
            tabBarController?.sidebar.preferredLayout = .overlap
        }
        updateScrollIndicator()
        separator.isHidden = false
        separator.alpha = 1
        if detailNavigation?.transitionCoordinator == nil {
            navigationItem.rightBarButtonItem = detailSizeButton
        }
        updateColumnGeometry()
        alignSeparator()
    }

    private func toggleDetailSize() {
        guard conversationIsSelected else { return }
        stopTitleAlignment()
        let expanded = !detailIsExpanded
        if !expanded {
            messages.prepareForNarrowerPane(splitDetailWidth)
        }
        let transition = UUID()
        detailSizeTransition = transition
        updateNavigationTitles()
        separator.isHidden = false
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.setDetailExpanded(expanded)
            self.messages.resizeBubbleBackgrounds(
                expandingTo: expanded ? self.fullWidth - self.view.safeAreaInsets.right : nil
            )
            self.view.layoutIfNeeded()
        } completion: { [weak self] finished in
            guard let self, detailSizeTransition == transition else { return }
            detailSizeTransition = nil
            messages.finishBubbleResize()
            updateColumnGeometry()
            updateNavigationTitles()
            if finished && conversationIsSelected {
                separator.isHidden = expanded
            }
        }
    }

    private func setDetailExpanded(_ expanded: Bool) {
        guard expanded != detailIsExpanded else { return }
        detailIsExpanded = expanded
        updateColumnGeometry()
        updateDetailSizeButton()
    }

    private func updateDetailSizeButton() {
        let imageName = detailIsExpanded
            ? "arrow.down.right.and.arrow.up.left"
            : "arrow.up.left.and.arrow.down.right"
        detailSizeButton.image = UIImage(systemName: imageName)
        detailSizeButton.accessibilityLabel = detailIsExpanded ? "会話一覧を表示" : "会話詳細を拡大"
    }

    private func closeConversation() {
        stopTitleAlignment()
        pendingConversation = nil
        guard let sidebar = tabBarController?.sidebar, sidebar.preferredPlacement != .tabBar,
              sidebar.isHidden else {
            clearConversation()
            hideDetail()
            return
        }
        openTiledSidebar()
    }

    private func openTiledSidebar() {
        guard let sidebar = tabBarController?.sidebar, sidebar.preferredPlacement != .tabBar,
              sidebar.isHidden else { return }
        sidebar.preferredLayout = .tile
        sidebar.isHidden = false
    }

    private func clearConversation() {
        stopTitleAlignment()
        list.clearSelection()
        conversationIsSelected = false
        detailSizeTransition = nil
        messages.finishBubbleResize()
        updateScrollIndicator()
        separator.alpha = 0
        navigationItem.rightBarButtonItem = nil
        setDetailExpanded(false)
        updateColumnGeometry()
    }

    var selectedConversation: String? {
        conversationIsSelected ? detailTitle : pendingConversation
    }

    func restoreConversation(_ title: String?) {
        loadViewIfNeeded()
        sidebarTransition = nil
        pendingConversation = nil
        clearConversation()
        hideDetail()
        if let title {
            list.selectConversation(title)
            detail.navigationItem.title = title
            showConversation(title)
            navigationItem.rightBarButtonItem = detailSizeButton
        }
    }

    func refreshRestoredDetailToolbar() {
        DispatchQueue.main.async { [weak self] in
            guard let self, conversationIsSelected, detailNavigation?.topViewController === detail else { return }
            navigationItem.rightBarButtonItem = nil
            navigationItem.rightBarButtonItem = detailSizeButton
            navigationController?.setNeedsUpdateOfVerticalBarConfiguration()
        }
    }

    private func hideDetail() {
        detailNavigation?.popToRootViewController(animated: false)
        detailTitle = nil
        detail.navigationItem.title = nil
        messages.showConversation(nil)
        separator.isHidden = true
        updateColumnGeometry()
    }

    private func openMeetingPlace() {
        guard conversationIsSelected, let detailNavigation,
              detailNavigation.topViewController === detail,
              detailNavigation.transitionCoordinator == nil else { return }

        let destination = makeMeetingPlace()
        navigationItem.rightBarButtonItem = nil
        detailNavigation.pushViewController(destination, animated: true)
    }

    func navigationController(
        _ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool
    ) {
        guard navigationController === detailNavigation, viewController === detail, conversationIsSelected else { return }
        navigationItem.rightBarButtonItem = detailSizeButton
        self.navigationController?.setNeedsUpdateOfVerticalBarConfiguration()
    }

    private func configureDetail() {
        messages.onOpenMeetingPlace = { [weak self] in self?.openMeetingPlace() }
        detail.navigationItem.backButtonDisplayMode = .minimal
        detail.view.backgroundColor = conversationPaneBackground
        detail.view.clipsToBounds = true

        detail.addChild(messages)
        messages.view.translatesAutoresizingMaskIntoConstraints = false
        detail.view.addSubview(messages.view)
        let content = detail.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            messages.view.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            messages.view.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            messages.view.topAnchor.constraint(equalTo: detail.view.topAnchor)
        ])
        let composerTrailing = installChatInputBar(
            messages.composer, in: detail.view, below: messages.view,
            horizontalInset: ChatMessagesViewController.horizontalInset, tracking: messages.textField
        )
        messages.alignComposerTrailing(composerTrailing)
        messages.didMove(toParent: detail)
        detail.setContentScrollView(messages.collectionView, for: .top)
        updateDetailSizeButton()
    }
}

private final class ChatEdgeScrollIndicator {
    private let thumb = UIView()
    private var hideWork: DispatchWorkItem?
    private weak var trackedScrollView: UIScrollView?

    init() {
        thumb.backgroundColor = .label.withAlphaComponent(0.4)
        thumb.layer.cornerRadius = 1.5
        thumb.isUserInteractionEnabled = false
        thumb.alpha = 0
    }

    func detach() {
        hideWork?.cancel()
        thumb.alpha = 0
        thumb.removeFromSuperview()
        trackedScrollView = nil
    }

    func update(_ scrollView: UIScrollView, show: Bool = false) {
        let viewport = scrollView.convert(scrollView.bounds, to: scrollView.window)
        guard let window = scrollView.window,
              window.bounds.maxX - viewport.maxX > 6 else {
            scrollView.showsVerticalScrollIndicator = true
            detach()
            return
        }
        if trackedScrollView !== scrollView {
            detach()
            trackedScrollView = scrollView
        }
        if thumb.superview !== window {
            window.addSubview(thumb)
        }
        scrollView.showsVerticalScrollIndicator = false
        let insets = scrollView.adjustedContentInset
        let trackHeight = viewport.height - insets.top - insets.bottom - 6
        let scrollRange = scrollView.contentSize.height + insets.top + insets.bottom - viewport.height
        guard trackHeight > 0, scrollRange > 0 else {
            thumb.alpha = 0
            return
        }

        let thumbHeight = min(trackHeight, max(24, trackHeight * viewport.height / (viewport.height + scrollRange)))
        let progress = min(1, max(0, (scrollView.contentOffset.y + insets.top) / scrollRange))
        thumb.frame = CGRect(
            x: window.bounds.maxX - 6,
            y: viewport.minY + insets.top + 3 + (trackHeight - thumbHeight) * progress,
            width: 3,
            height: thumbHeight
        )

        guard show else { return }
        hideWork?.cancel()
        thumb.layer.removeAllAnimations()
        thumb.alpha = 1
        let hide = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.25) { self?.thumb.alpha = 0 }
        }
        hideWork = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: hide)
    }

}

private final class ChatInputPane: UIViewController {
    enum Placement {
        case top
        case bottom
    }

    private let content: UIViewController
    private let inputBar: UIView
    private let placement: Placement
    private let edgeScrollIndicator = ChatEdgeScrollIndicator()
    private var observesScroll = false

    init(content: UIViewController, inputBar: UIView, placement: Placement = .bottom) {
        self.content = content
        self.inputBar = inputBar
        self.placement = placement
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = conversationPaneBackground
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content.view)
        NSLayoutConstraint.activate([
            content.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            content.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])
        switch placement {
        case .top:
            view.keyboardLayoutGuide.usesBottomSafeArea = false
            setContentScrollView(content.view as? UIScrollView, for: .bottom)
            addChatInputBar(inputBar, to: view)
            NSLayoutConstraint.activate([
                inputBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
                content.view.topAnchor.constraint(equalTo: view.topAnchor),
                content.view.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
            ])
        case .bottom:
            content.view.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
            installChatInputBar(inputBar, in: view, below: content.view,
                                horizontalInset: ChatMessagesViewController.horizontalInset)
        }
        let onScroll: () -> Void = { [weak self] in self?.updateScrollIndicator(show: true) }
        (content as? ChatListViewController)?.onScroll = onScroll
        (content as? ChatMessagesViewController)?.onScroll = onScroll
        content.didMove(toParent: self)
        setContentScrollView(content.view as? UIScrollView, for: .top)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        observesScroll = true
        updateScrollIndicator()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        observesScroll = false
        edgeScrollIndicator.detach()
    }

    private func updateScrollIndicator(show: Bool = false) {
        guard observesScroll else { return }
        let scrollView = (content as? ChatListViewController)?.collectionView
            ?? (content as? ChatMessagesViewController)?.collectionView
        if let scrollView {
            edgeScrollIndicator.update(scrollView, show: show)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateScrollIndicator()
        guard placement == .top else { return }
        let topInset = inputBar.frame.maxY + 8 - view.safeAreaLayoutGuide.layoutFrame.minY
        if content.additionalSafeAreaInsets.top != topInset {
            content.additionalSafeAreaInsets.top = topInset
        }
    }

}

@discardableResult
private func addChatInputBar(
    _ bar: UIView, to host: UIView, horizontalInset: CGFloat = 16,
    leadingInset: CGFloat? = nil, minimumHeight: CGFloat = 44
) -> NSLayoutConstraint {
    bar.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(bar)
    let trailing = bar.trailingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.trailingAnchor, constant: -horizontalInset)
    NSLayoutConstraint.activate([
        bar.leadingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.leadingAnchor, constant: leadingInset ?? horizontalInset),
        trailing,
        bar.heightAnchor.constraint(greaterThanOrEqualToConstant: minimumHeight)
    ])
    return trailing
}

@discardableResult
private func installChatInputBar(
    _ bar: UIView, in host: UIView, below content: UIView, horizontalInset: CGFloat = 16,
    tracking field: UITextField? = nil
) -> NSLayoutConstraint {
    let trailing = addChatInputBar(bar, to: host, horizontalInset: horizontalInset)
    // The glass ends 1.5 pt inside the composer, so its visible gap is 28 pt.
    positionBottomInput(bar, in: host, over: content, bottomInset: 26.5, tracking: field)
    return trailing
}

private func positionBottomInput(
    _ bar: UIView, in host: UIView, over content: UIView, bottomInset: CGFloat, tracking field: UITextField?
) {
    let keyboard = host.keyboardLayoutGuide
    keyboard.usesBottomSafeArea = false
    let restingPosition = bar.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -bottomInset)
    restingPosition.priority = .defaultHigh
    restingPosition.isActive = true

    let aboveKeyboard = [
        bar.bottomAnchor.constraint(lessThanOrEqualTo: keyboard.topAnchor, constant: -8),
        content.bottomAnchor.constraint(equalTo: keyboard.topAnchor)
    ]
    let fullHeight = content.bottomAnchor.constraint(equalTo: host.bottomAnchor)
    guard let field else {
        NSLayoutConstraint.activate(aboveKeyboard)
        return
    }
    fullHeight.isActive = true
    field.addAction(UIAction { _ in
        fullHeight.isActive = false
        NSLayoutConstraint.activate(aboveKeyboard)
    }, for: .editingDidBegin)
    field.addAction(UIAction { _ in
        NSLayoutConstraint.deactivate(aboveKeyboard)
        fullHeight.isActive = true
    }, for: .editingDidEnd)
}

extension UIScrollView {
    func reserveBottomSpace(for bar: UIView?) {
        let systemInset = adjustedContentInset.bottom - contentInset.bottom
        var overlap: CGFloat = 0
        if let bar, !bar.isHidden, let host = superview, bar.window != nil {
            // The viewport frame stays fixed as the scroll view's bounds origin moves.
            let barFrame = host.convert(bar.bounds, from: bar)
            if frame.intersects(barFrame) {
                overlap = frame.maxY - barFrame.minY
            }
        }
        let bottomInset = max(0, safeAreaInsets.bottom - systemInset, overlap - systemInset)
        let halfPixel = 0.5 / max(1, traitCollection.displayScale)
        if abs(contentInset.bottom - bottomInset) >= halfPixel {
            contentInset.bottom = bottomInset
        }
    }
}

private func makeMeetingPlace() -> UIViewController {
    let destination = UIViewController()
    destination.title = "待ち合わせ場所"
    destination.view.backgroundColor = conversationPaneBackground
    let location = UILabel()
    location.text = "14時に駅の改札前"
    location.font = .preferredFont(forTextStyle: .body)
    location.adjustsFontForContentSizeCategory = true
    location.numberOfLines = 0
    location.translatesAutoresizingMaskIntoConstraints = false
    destination.view.addSubview(location)
    let content = destination.view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
        location.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
        location.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
        location.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20)
    ])
    return destination
}

private final class ConversationTransitionControl: UIControl {
    private weak var chat: ChatSplitViewController?
    private var trackedRow: IndexPath?
    private var touchOrigin = CGPoint.zero

    init(chat: ChatSplitViewController) {
        self.chat = chat
        super.init(frame: .zero)
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        conversationRow(at: point) != nil
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        touchOrigin = touch.location(in: self)
        trackedRow = conversationRow(at: touchOrigin)
        return trackedRow != nil
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let point = touch.location(in: self)
        return hypot(point.x - touchOrigin.x, point.y - touchOrigin.y) <= 10
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        defer { trackedRow = nil }
        guard let touch, let trackedRow, continueTracking(touch, with: event),
              conversationRow(at: touch.location(in: self)) == trackedRow else { return }
        chat?.toggleConversationSelection(at: trackedRow)
    }

    private func conversationRow(at point: CGPoint) -> IndexPath? {
        guard let window else { return nil }
        return chat?.conversationRowDuringTransition(at: convert(point, to: window), in: window)
    }
}

private final class ConversationTitleCell: UICollectionViewListCell {
    lazy var trailingSeparatorConstraint = separatorLayoutGuide.trailingAnchor.constraint(equalTo: trailingAnchor)
    let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        automaticallyUpdatesBackgroundConfiguration = false
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        layoutAttributes.size.height = ceil(UIFontMetrics(forTextStyle: .body).scaledValue(
            for: 53, compatibleWith: traitCollection
        ))
        return layoutAttributes
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class ChatListViewController: UICollectionViewController {
    var separatorsReachTrailingEdge = false {
        didSet {
            guard separatorsReachTrailingEdge != oldValue else { return }
            for case let cell as ConversationTitleCell in collectionView.visibleCells {
                cell.trailingSeparatorConstraint.isActive = separatorsReachTrailingEdge
            }
        }
    }
    private let chats = (1...20).map { "サンプルチャット \($0)" }
    private lazy var filteredChats = chats
    private var selectedTitle: String?
    var selectedRow: IndexPath? {
        selectedTitle.flatMap { filteredChats.firstIndex(of: $0) }.map { IndexPath(item: $0, section: 0) }
    }

    private(set) lazy var searchField: UISearchTextField = {
        let field = UISearchTextField()
        field.placeholder = "検索"
        field.accessibilityLabel = "会話を検索"
        field.returnKeyType = .done
        field.addAction(UIAction { [weak self] _ in self?.filterConversations() }, for: .editingChanged)
        field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
        return field
    }()

    var searchText: String { searchField.text ?? "" }

    func setSearchText(_ text: String) {
        guard text != searchText else { return }
        searchField.text = text
        filterConversations()
    }

    private func filterConversations() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        filteredChats = query.isEmpty ? chats : chats.filter { $0.localizedStandardContains(query) }
        collectionView.reloadData()
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }
    var onSelectionChange: ((String?) -> Void)?
    var onScroll: (() -> Void)?

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll?()
    }

    func toggleSelection(at row: IndexPath) {
        guard filteredChats.indices.contains(row.item) else { return }
        let title = filteredChats[row.item]
        setSelectedTitle(selectedTitle == title ? nil : title)
        searchField.resignFirstResponder()
        onSelectionChange?(selectedTitle)
    }

    func selectConversation(_ title: String) {
        setSelectedTitle(title)
    }

    func clearSelection() {
        setSelectedTitle(nil)
    }

    private func setSelectedTitle(_ title: String?) {
        guard title != selectedTitle else { return }
        let previousRow = selectedRow
        selectedTitle = title
        let changedRows = [previousRow, selectedRow].compactMap { $0 }
        for indexPath in changedRows {
            if let cell = collectionView.cellForItem(at: indexPath) as? ConversationTitleCell {
                updateSelection(of: cell, at: indexPath)
            }
        }
    }

    private let cellRegistration = UICollectionView.CellRegistration<ConversationTitleCell, String> {
        cell, _, title in
        cell.titleLabel.text = title
        cell.accessibilityLabel = title
    }

    private let searchAtTop: Bool

    init(searchAtTop: Bool = false) {
        self.searchAtTop = searchAtTop
        let configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (controller: ChatListViewController, _) in
            controller.collectionView.collectionViewLayout.invalidateLayout()
        }
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.topEdgeEffect.style = .soft
        collectionView.keyboardDismissMode = .interactive
        collectionView.backgroundColor = conversationPaneBackground
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        let topInset = view.safeAreaInsets.top
        if collectionView.contentInset.top != topInset {
            let offset = collectionView.contentOffset.y + collectionView.contentInset.top
            collectionView.contentInset.top = topInset
            collectionView.contentOffset.y = offset - topInset
            collectionView.verticalScrollIndicatorInsets.top = topInset
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        collectionView.reserveBottomSpace(for: searchAtTop ? nil : searchField)
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        filteredChats.count
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueConfiguredReusableCell(
            using: cellRegistration, for: indexPath, item: filteredChats[indexPath.item]
        )
        cell.trailingSeparatorConstraint.isActive = separatorsReachTrailingEdge
        updateSelection(of: cell, at: indexPath)
        return cell
    }

    private func updateSelection(of cell: ConversationTitleCell, at indexPath: IndexPath) {
        let isSelected = indexPath == selectedRow
        var background = UIBackgroundConfiguration.clear()
        if isSelected {
            background.backgroundColor = nil
        }
        cell.backgroundConfiguration = background
        cell.titleLabel.textColor = isSelected ? .white : .label
        if isSelected {
            cell.accessibilityTraits.insert(.selected)
        } else {
            cell.accessibilityTraits.remove(.selected)
        }
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        toggleSelection(at: indexPath)
    }
}
