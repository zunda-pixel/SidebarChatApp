import AnimationTesting
import UIKit
import UIKitCorePrivate

final class ChatSplitViewController: UIViewController, UINavigationControllerDelegate {
    private let split = UISplitViewController(style: .doubleColumn)
    private let listColumn = UIViewController()
    private var detailConversationID: Conversation.ID?
    private var detailTitle: String? {
        detailConversationID.flatMap { messageSession.conversation(withID: $0)?.title }
    }
    private let separator = UIView()
    private lazy var list = ChatListViewController(messageSession: messageSession)
    private let edgeScrollIndicator = ChatEdgeScrollIndicator()
    private let messages = ChatMessagesViewController()

    var messageSession: ChatMessageSession { messages.messageSession }
    var searchText: String { list.searchText }

    func setSearchText(_ text: String) {
        list.setSearchText(text)
    }
    private let detail = ChatDetailViewController()
    private var detailNavigation: ChatDetailNavigationController?
    private var titleAlignmentLink: CADisplayLink?
    private weak var titleAlignmentControl: UIView?
    private var alignsOutgoingTitle = false
    private var titleAlignmentTransform = CATransform3DIdentity
    private var titleAlignmentSample: (paneX: CGFloat, titleX: CGFloat)?
    private var titleAlignmentFinishing: (since: CFTimeInterval, settledFrames: Int)?
    private var detailIsExpanded = false
    private lazy var messagesMinimumWidth = messages.view.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
    private var detailSizeTransition: UUID?
    private lazy var splitLeading = split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor)
    private lazy var splitTrailing = split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
    private lazy var listTrailing = list.view.trailingAnchor.constraint(equalTo: listColumn.view.trailingAnchor)
    private var selectTrailing: NSLayoutConstraint?
    private let selectTrailingMargin: CGFloat = 20
    private let listFraction: CGFloat = 0.42
    private let sidebarWidth: CGFloat = 280
    /// UIKit moves the tiled sidebar with a critically damped spring of stiffness 341,
    /// which is a 0.34 s perceptual duration.
    private let sidebarSpringDuration: TimeInterval = 0.34
    private var hingePosition: CGFloat?
    private lazy var detailSizeButton = UIBarButtonItem(
        image: nil,
        primaryAction: UIAction { [weak self] _ in self?.toggleDetailSize() }
    )
    private var conversationIsSelected = false
    private var pendingConversation: Conversation.ID?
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
        listColumn.navigationItem.title = "Conversations"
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
            list.view.topAnchor.constraint(equalTo: listColumn.view.topAnchor),
            list.view.bottomAnchor.constraint(equalTo: listColumn.view.bottomAnchor)
        ])
        listColumn.setContentScrollView(list.collectionView, for: .top)
        listColumn.setContentScrollView(list.collectionView, for: .bottom)
        list.didMove(toParent: listColumn)
        list.installSelectionControls(in: listColumn, usesSeparateSelectBar: true)
        // The detail exits behind the toolbar. Keep Select anchored to the visible list edge.
        let selectBar = list.selectBar
        let bar = primary.navigationBar
        bar.addSubview(selectBar)
        let trailing = selectBar.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -selectTrailingMargin)
        selectTrailing = trailing
        NSLayoutConstraint.activate([
            trailing,
            selectBar.topAnchor.constraint(equalTo: bar.topAnchor),
            selectBar.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            selectBar.widthAnchor.constraint(equalToConstant: 120)
        ])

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

        list.onScrollBeginDragging = { [weak self] in
            guard let self, conversationIsSelected, !isMovingPanes else { return }
            list.collectionView.showsVerticalScrollIndicator = true
        }
        list.onScroll = { [weak self] in
            guard let self, !conversationIsSelected else { return }
            updateScrollIndicator(show: true)
        }
        messages.onScroll = { [weak self] in
            guard let self, conversationIsSelected, detailNavigation?.topViewController === detail else { return }
            updateScrollIndicator(show: true)
        }

        list.onSelectionChange = { [weak self] id in
            if let id {
                self?.selectConversation(id)
            } else {
                self?.closeConversation()
            }
        }
        list.onDeleteConversations = { [weak self] ids in
            guard let self, let selectedConversation, ids.contains(selectedConversation) else { return }
            pendingConversation = nil
            clearConversation()
            hideDetail()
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

    func conversationRowDuringTransition(at point: CGPoint, in window: UIWindow) -> IndexPath? {
        guard sidebarTransition != nil, let sidebar = tabBarController?.sidebar,
              sidebar.preferredLayout == .tile else { return nil }

        // The controller's view wraps the collection view. Convert into the collection view,
        // whose bounds origin carries the scroll offset.
        let listLayer = list.collectionView.layer.presentation() ?? list.collectionView.layer
        let windowLayer = window.layer.presentation() ?? window.layer
        let location = listLayer.convert(point, from: windowLayer)
        guard listLayer.bounds.contains(location), let row = list.collectionView.indexPathForItem(at: location),
              !sidebar.isHidden || row == list.selectedRow else { return nil }
        return row
    }

    func toggleConversationSelection(at row: IndexPath) {
        list.toggleSelection(at: row)
    }

    func sidebarVisibilityWillChange(
        _ sidebar: UITabBarController.Sidebar, animator: any UITabBarController.Sidebar.Animating
    ) {
        let transition = UUID()
        sidebarTransition = transition
        let interval = AppInstrumentation.shared.begin(
            "transition.sidebar", animation: true, input: ["opening": "\(!sidebar.isHidden)"]
        )
        updateScrollIndicator()
        // While the sidebar hides, UIKit can briefly apply a wider leading safe-area inset to the
        // detail. Keep the messages at their settled width so the flipped list is not resized
        // inside the animation, which would shift its scroll position and edge effect.
        messagesMinimumWidth.isActive = false
        if sidebar.isHidden, detailConversationID != nil {
            messages.view.layoutIfNeeded()
            messagesMinimumWidth.constant = messages.view.bounds.width
            messagesMinimumWidth.isActive = true
        }
        animator.addAnimations { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            if sidebar.isHidden {
                showPendingConversation()
            } else if sidebar.preferredLayout == .tile {
                clearConversation()
                if detailConversationID != nil {
                    startTitleAlignment(outgoing: true)
                }
            }
            view.layoutIfNeeded()
            detailNavigation?.layoutTitle()
        }
        animator.addCompletion { [weak self] in
            AppInstrumentation.shared.end(interval)
            guard let self, sidebarTransition == transition else { return }
            sidebarTransition = nil
            messagesMinimumWidth.isActive = false
            if sidebar.isHidden {
                showPendingConversation()
                sidebar.preferredLayout = conversationIsSelected ? .overlap : .tile
            }
            if !conversationIsSelected {
                hideDetail()
            }
            stopTitleAlignment()
            updateNavigationTitles()
            updateScrollIndicator()
        }
    }

    private func showPendingConversation() {
        guard let id = pendingConversation else { return }
        pendingConversation = nil
        showConversation(id)
    }

    private var isMovingPanes: Bool {
        sidebarTransition != nil || titleAlignmentLink != nil || detailSizeTransition != nil
    }

    private func updateScrollIndicator(show: Bool = false) {
        if isMovingPanes {
            edgeScrollIndicator.detach()
            list.collectionView.showsVerticalScrollIndicator = false
            messages.collectionView.showsVerticalScrollIndicator = false
            return
        }
        let visible = conversationIsSelected ? messages.collectionView : list.collectionView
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
        updateHingePosition()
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
        let title = detailTitle
        if detail.navigationItem.title != title {
            detail.navigationItem.title = title
        }
    }

    private var fullWidth: CGFloat { view.window?.bounds.width ?? view.bounds.width }

    private var splitListWidth: CGFloat { hingePosition ?? fullWidth * listFraction }

    private func updateHingePosition() {
        let position = view.reservedRegions(kind: .division)
            .map(\.frame)
            .first { $0.height > $0.width && $0.midX > view.bounds.minX && $0.midX < view.bounds.maxX }?
            .midX
        guard hingePosition != position else { return }
        hingePosition = position
        guard conversationIsSelected else { return }
        detailSizeTransition = nil
        messages.finishBubbleResize()
        updateColumnGeometry()
        updatePrimaryColumnVisibility()
    }

    private func updatePrimaryColumnVisibility() {
        separator.isHidden = detailIsExpanded
        if hingePosition != nil && detailIsExpanded {
            split.hide(.primary)
        } else {
            split.show(.primary)
        }
    }

    private var splitDetailWidth: CGFloat {
        max(0, fullWidth - splitListWidth - view.safeAreaInsets.right)
    }

    private func updateColumnGeometry() {
        let listWidth = splitListWidth
        let toolbarInset = view.safeAreaInsets.right
        list.separatorsExtendToTrailingEdge = !conversationIsSelected
        messages.setVerticalToolbarVisible(toolbarInset > 0 && tabBarController?.sidebar.isAvailable == true)
        let detailWidth = splitDetailWidth
        if detailSizeTransition == nil {
            messages.updatePaneWidth(detailIsExpanded ? fullWidth - toolbarInset : detailWidth)
        }
        // Keep the offscreen detail at its settled width. In folded split view,
        // UIKit fits the columns into the two reserved display regions.
        let minimumSecondaryWidth = hingePosition == nil || !conversationIsSelected ? detailWidth : 0
        if split.minimumSecondaryColumnWidth != minimumSecondaryWidth {
            split.minimumSecondaryColumnWidth = minimumSecondaryWidth
        }
        let outgoingInset = !conversationIsSelected && detailConversationID != nil ? toolbarInset : 0
        let trailing = conversationIsSelected ? 0 : detailWidth + outgoingInset
        let primary = conversationIsSelected ? listWidth : max(0, view.bounds.width - toolbarInset + outgoingInset)
        let listInset = -outgoingInset
        if listTrailing.constant != listInset {
            listTrailing.constant = listInset
            selectTrailing?.constant = listInset - selectTrailingMargin
        }
        if splitTrailing.constant != trailing {
            splitTrailing.constant = trailing
        }
        let minimumPrimary = conversationIsSelected ? min(sidebarWidth, listWidth) : primary
        if split.minimumPrimaryColumnWidth != minimumPrimary {
            split.minimumPrimaryColumnWidth = minimumPrimary
        }
        if split.preferredPrimaryColumnWidth != primary {
            split.preferredPrimaryColumnWidth = primary
        }
        // UIKit can clamp the primary column below the preferred width.
        let leading = detailIsExpanded && hingePosition == nil ? -split.primaryColumnWidth : 0
        if splitLeading.constant != leading {
            splitLeading.constant = leading
        }
        // UIKit overlays the list when the columns briefly exceed the width, as they do before the
        // vertical toolbar's safe area arrives during rotation, and does not return to tiling.
        if split.displayMode == .oneOverSecondary {
            split.preferredDisplayMode = .automatic
            split.preferredDisplayMode = .oneBesideSecondary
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

    private func selectConversation(_ id: Conversation.ID) {
        guard let conversation = messageSession.conversation(withID: id) else { return }
        if let sidebar = tabBarController?.sidebar,
           sidebarTransition != nil, !sidebar.isHidden, sidebar.preferredLayout == .tile {
            // Resolve the list-only geometry before UIKit reverses the sidebar. Dropping the
            // outgoing inset narrows the column but not the list. Animate it with UIKit's
            // sidebar spring so the list stays inside its column instead of being clipped.
            detailConversationID = nil
            UIView.animate(springDuration: sidebarSpringDuration, bounce: 0) {
                self.updateColumnGeometry()
                self.view.layoutIfNeeded()
            }
        }
        let isNewConversation = detailConversationID != id
        detailConversationID = id
        detail.navigationItem.title = conversation.title
        messages.showConversation(id)
        if isNewConversation {
            detailNavigation?.popToRootViewController(animated: conversationIsSelected && sidebarTransition == nil)
        }
        if !conversationIsSelected {
            if separator.isHidden {
                separator.alpha = 1
            }
            // Lay out the native title while the already-sized detail column is still offscreen.
            detailNavigation?.layoutTitle()
            messages.prepareForPresentation()
            startTitleAlignment()
        }
        if let sidebar = tabBarController?.sidebar, sidebar.preferredPlacement != .tabBar,
           sidebarTransition != nil || !sidebar.isHidden {
            pendingConversation = id
            if !sidebar.isHidden {
                sidebar.isHidden = true
            }
            return
        }
        guard !conversationIsSelected else {
            showConversation(id)
            return
        }
        let interval = AppInstrumentation.shared.begin(
            "transition.open", animation: true, input: ["conversation": conversation.title]
        )
        #if ANIMATION_TESTING_DEFECTS
        ExperimentalDefects.didBeginOpening(messages: messages)
        #endif
        let animator = UIViewPropertyAnimator.runningPropertyAnimator(
            withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]
        ) {
            self.showConversation(id)
            self.view.layoutIfNeeded()
            self.detailNavigation?.layoutTitle()
        }
        animator.addCompletion { [weak self] _ in
            AppInstrumentation.shared.end(interval)
            self?.finishTitleAlignment()
            self?.updateScrollIndicator()
            #if ANIMATION_TESTING_DEFECTS
            if let self {
                ExperimentalDefects.didFinishOpening(messages: messages) { [weak self] in
                    self?.list.selectConversation(id)
                    self?.showConversation(id)
                }
            }
            #endif
        }
        // Scenarios can take over this running animator; otherwise nothing changes.
        AppInstrumentation.animators.adopt(animator, name: "transition.open")
    }

    private func startTitleAlignment(outgoing: Bool = false) {
        alignsOutgoingTitle = outgoing
        // A new transition takes over a correction that was waiting for the title to settle.
        titleAlignmentFinishing = nil
        guard titleAlignmentLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(correctNativeTitle(_:)))
        titleAlignmentLink = link
        updateScrollIndicator()
        link.add(to: .main, forMode: .common)
    }

    /// UIKit's own title animation can outlast the panes. Keep correcting until it settles,
    /// so the title does not fall back to an intermediate position when the panes stop.
    private func finishTitleAlignment() {
        guard titleAlignmentLink != nil else { return }
        titleAlignmentFinishing = (CACurrentMediaTime(), 0)
    }

    private func stopTitleAlignment() {
        titleAlignmentSample = nil
        titleAlignmentFinishing = nil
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
              let columnLayer = listColumn.view.layer.presentation(),
              let listLayer = list.view.layer.presentation(),
              let windowLayer = window.layer.presentation() else { return }
        let titleX = titleLayer.convert(titleLayer.bounds.origin, to: windowLayer).x
        func trailing(_ layer: CALayer) -> CGFloat {
            layer.convert(CGPoint(x: layer.bounds.maxX, y: layer.bounds.minY), to: windowLayer).x
        }
        // The list column covers the detail. When a reversal leaves the column wider than the
        // list, start the incoming title after the column so the column does not cover it.
        var paneX = alignsOutgoingTitle ? trailing(columnLayer) : max(trailing(listLayer), trailing(columnLayer))
        #if ANIMATION_TESTING_DEFECTS
        paneX = ExperimentalDefects.titlePaneX(paneX)
        #endif
        if let finishing = titleAlignmentFinishing, let previous = titleAlignmentSample {
            let settled = abs(paneX - previous.paneX) < 0.25 && abs(titleX - previous.titleX) < 0.25
            let settledFrames = settled ? finishing.settledFrames + 1 : 0
            titleAlignmentFinishing = (finishing.since, settledFrames)
            if settledFrames >= 3 || CACurrentMediaTime() - finishing.since > 1 {
                stopTitleAlignment()
                updateScrollIndicator()
                return
            }
        }
        titleAlignmentSample = (paneX, titleX)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        control.layer.sublayerTransform = CATransform3DTranslate(titleAlignmentTransform, paneX + 20 - titleX, 0, 0)
        CATransaction.commit()
    }

    private func showConversation(_ id: Conversation.ID) {
        detailConversationID = id
        messages.showConversation(id)
        conversationIsSelected = true
        if sidebarTransition == nil {
            tabBarController?.sidebar.preferredLayout = .overlap
        }
        updateScrollIndicator()
        separator.isHidden = false
        separator.alpha = 1
        if detailNavigation?.transitionCoordinator == nil {
            navigationItem.setRightBarButton(detailSizeButton, animated: false)
        }
        updateColumnGeometry()
        alignSeparator()
    }

    private func toggleDetailSize() {
        guard conversationIsSelected else { return }
        stopTitleAlignment()
        let expanded = !detailIsExpanded
        if hingePosition != nil {
            setDetailExpanded(expanded)
            return
        }
        if !expanded {
            messages.prepareForNarrowerPane(splitDetailWidth)
        }
        let transition = UUID()
        detailSizeTransition = transition
        updateScrollIndicator()
        updateNavigationTitles()
        separator.isHidden = false
        let interval = AppInstrumentation.shared.begin(
            "transition.detailSize", animation: true, input: ["expanded": "\(expanded)"]
        )
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.setDetailExpanded(expanded)
            self.messages.resizeBubbleBackgrounds(
                expandingTo: expanded ? self.fullWidth - self.view.safeAreaInsets.right : nil
            )
            self.view.layoutIfNeeded()
        } completion: { [weak self] finished in
            AppInstrumentation.shared.end(interval)
            guard let self, detailSizeTransition == transition else { return }
            detailSizeTransition = nil
            messages.finishBubbleResize()
            updateColumnGeometry()
            updateNavigationTitles()
            updateScrollIndicator()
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
        if hingePosition != nil {
            updatePrimaryColumnVisibility()
        }
    }

    private func updateDetailSizeButton() {
        let imageName = detailIsExpanded
            ? "arrow.down.right.and.arrow.up.left"
            : "arrow.up.left.and.arrow.down.right"
        detailSizeButton.image = UIImage(systemName: imageName)
        detailSizeButton.accessibilityLabel = detailIsExpanded ? "Show Conversations" : "Expand Conversation"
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
        navigationItem.setRightBarButton(nil, animated: false)
        setDetailExpanded(false)
        updateColumnGeometry()
    }

    var messageScrollPosition: ChatMessagesViewController.ScrollPosition? { messages.scrollPosition() }

    var selectedConversation: Conversation.ID? {
        conversationIsSelected ? detailConversationID : pendingConversation
    }

    func restoreConversation(_ id: Conversation.ID?, scrollPosition: ChatMessagesViewController.ScrollPosition? = nil) {
        loadViewIfNeeded()
        sidebarTransition = nil
        messagesMinimumWidth.isActive = false
        pendingConversation = nil
        clearConversation()
        hideDetail()
        if let id, let conversation = messageSession.conversation(withID: id) {
            list.selectConversation(id)
            detail.navigationItem.title = conversation.title
            showConversation(id)
            messages.restoreScrollPosition(scrollPosition)
            navigationItem.setRightBarButton(detailSizeButton, animated: false)
        }
    }

    func refreshRestoredDetailToolbar() {
        DispatchQueue.main.async { [weak self] in
            guard let self, conversationIsSelected, detailNavigation?.topViewController === detail else { return }
            navigationItem.setRightBarButton(nil, animated: false)
            navigationItem.setRightBarButton(detailSizeButton, animated: false)
            navigationController?.setNeedsUpdateOfVerticalBarConfiguration()
        }
    }

    private func hideDetail() {
        detailNavigation?.popToRootViewController(animated: false)
        detailConversationID = nil
        detail.navigationItem.title = nil
        messages.showConversation(nil)
        separator.isHidden = true
        updateColumnGeometry()
    }

    private func openMeetingPlace() {
        guard conversationIsSelected, let detailNavigation,
              detailNavigation.topViewController === detail,
              detailNavigation.transitionCoordinator == nil else { return }

        let destination = MeetingPlaceViewController()
        navigationItem.setRightBarButton(nil, animated: false)
        detailNavigation.pushViewController(destination, animated: true)
    }

    func navigationController(
        _ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool
    ) {
        guard navigationController === detailNavigation, viewController === detail, conversationIsSelected else { return }
        navigationItem.setRightBarButton(detailSizeButton, animated: false)
        self.navigationController?.setNeedsUpdateOfVerticalBarConfiguration()
    }

    /// Yields to `messagesMinimumWidth` during sidebar transitions.
    private func messagesLeading(to content: UILayoutGuide) -> NSLayoutConstraint {
        let leading = messages.view.leadingAnchor.constraint(equalTo: content.leadingAnchor)
        leading.priority = .required - 1
        return leading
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
            messagesLeading(to: content),
            messages.view.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            messages.view.topAnchor.constraint(equalTo: detail.view.topAnchor)
        ])
        let composerTrailing = installChatInputBar(
            messages.composer, in: detail.view, below: messages.view,
            horizontalInset: ChatMessagesViewController.horizontalInset, tracksKeyboardFocus: true
        )
        messages.alignComposerTrailing(composerTrailing)
        messages.didMove(toParent: detail)
        updateDetailSizeButton()
    }
}

extension ChatSplitViewController {
    /// Elements and state for Animation Testing scenarios.
    func installAnimationTestingProbes(_ probe: AnimationProbe) {
        probe.track("list") { [weak self] in self?.list.view }
        probe.track("divider") { [weak self] in self?.separator }
        probe.track("title.list") { [weak self] in
            self?.listColumn.navigationController.flatMap { label(in: $0.navigationBar, text: "Conversations") }
        }
        probe.track("title.detail") { [weak self] in
            guard let self, let title = detailTitle, let bar = detailNavigation?.navigationBar else { return nil }
            return label(in: bar, text: title)
        }
        probe.track("detail") { [weak self] in self?.messages.view }
        probe.track("composer") { [weak self] in self?.messages.composer }
        probe.track("select") { [weak self] in self?.list.selectBar }
        probe.trackGroup("message.") { [weak self] in self?.messages.visibleBubbles() ?? [] }
    }

    var animationTestingState: [String: String] {
        func title(_ id: Conversation.ID?) -> String {
            id.flatMap { messageSession.conversation(withID: $0)?.title } ?? "none"
        }
        return [
            "listSelection": title(list.selectedConversationID),
            "detailConversation": title(detailConversationID),
            "pendingConversation": title(pendingConversation),
            "conversationSelected": "\(conversationIsSelected)",
            "detailTitle": detail.navigationItem.title ?? "none",
            "detailExpanded": "\(detailIsExpanded)",
            "messages": "\(messages.messageCount)",
            "sidebar": tabBarController.map { $0.sidebar.isHidden ? "hidden" : "visible" } ?? "unavailable",
        ]
    }

    func toggleRowForTesting(_ row: Int) {
        list.toggleSelection(at: IndexPath(item: row, section: 0))
    }

    func typeForTesting(_ text: String) {
        messages.composer.insertTextForTesting(text)
    }

    func toggleDetailSizeForTesting() {
        toggleDetailSize()
    }

    func sendForTesting() {
        messages.composer.sendForTesting()
    }
}

private func label(in view: UIView, text: String) -> UILabel? {
    if let label = view as? UILabel, label.text == text { return label }
    for subview in view.subviews {
        if let label = label(in: subview, text: text) { return label }
    }
    return nil
}

#Preview("Conversation in Split View", traits: .landscapeLeft) {
    let chat = ChatSplitViewController()
    let navigation = UINavigationController(rootViewController: chat)
    chat.restoreConversation(chat.messageSession.conversations[4].id)
    return navigation
}
