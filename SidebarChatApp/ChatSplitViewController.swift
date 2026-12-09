import AnimationTesting
import UIKit
import UIKitCorePrivate

final class ChatSplitViewController: UIViewController, UINavigationControllerDelegate {
    private let searchBarAligner = SearchBarAligner()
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
    private let detail = ChatDetailViewController()
    private var detailNavigation: ChatDetailNavigationController?
    private lazy var titleAligner = DetailTitleAligner(
        geometry: { [weak self] in
            guard let self, let navigation = detailNavigation, let window = view.window else { return nil }
            return .init(navigationBar: navigation.navigationBar, listColumn: listColumn.view, list: list.view, pane: messages.view, window: window)
        },
        onSettle: { [weak self] in self?.updateScrollIndicator() }
    )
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
    private var selectionSummary: ConversationSelectionViewController?
    var hasSelectionSummary: Bool { selectionSummary != nil }
    private var showsDetailColumn: Bool {
        conversationIsSelected || selectionSummary != nil
    }
    private var showsContact = false {
        didSet { (detail.navigationItem.titleView as? ConversationTitleButton)?.showsContact = showsContact }
    }
    /// Whether the conversation was expanded when the contact opened, to restore it on close.
    private var contactEndedExpansion = false
    /// How far the split extends past the trailing edge while the contact inspector slides in or out
    /// beside an expanded conversation.
    private var contactInspectorOffset: CGFloat = 0
    /// The contact inspector's content. UIKit keeps its column inside the visible area as the split
    /// widens, so the slide moves the content instead.
    private var contactInspectorColumn: UIView? {
        split.viewController(for: .inspector)?.view
    }
    private var contactInspectorWidth: CGFloat {
        contactInspectorColumn?.superview?.frame.width ?? 0
    }

    /// Has UIKit size the inspector for the split's current width. UIKit sizes the inspector relative
    /// to the split and otherwise keeps that width until one of its width settings changes.
    private func resizeContactInspector() {
        split.preferredInspectorColumnWidth = contactInspectorWidth + 1
        split.preferredInspectorColumnWidth = UISplitViewController.automaticDimension
    }

    /// Widens the split past the trailing edge until the gain equals the width UIKit gives the
    /// inspector, which places the inspector just off screen, and returns that offset.
    private func moveContactInspectorOffscreen() -> CGFloat {
        var offset = contactInspectorWidth
        for _ in 0..<8 {
            contactInspectorOffset = offset
            updateColumnGeometry()
            resizeContactInspector()
            view.layoutIfNeeded()
            if abs(contactInspectorWidth - offset) < 0.5 { break }
            offset = contactInspectorWidth
        }
        return offset
    }

    /// The detail size control, hidden while the contact inspector narrows the conversation.
    private var detailSizeItem: UIBarButtonItem? { showsContact || selectionSummary != nil ? nil : detailSizeButton }
    private var pendingConversation: Conversation.ID?
    private var sidebarTransition: UUID?
    private var allowsSidebarButtonOverride = false
    private var nativeSidebarAction: (item: UIBarButtonItem, action: UIAction?)?
    private lazy var openTiledSidebarAction = UIAction { [weak self] _ in
        self?.openTiledSidebar()
    }
    private lazy var transitionControl = ConversationTransitionControl(chat: self)

    var messageSession: ChatMessageSession { messages.messageSession }
    var searchText: String { list.searchText }

    func setSearchText(_ text: String) {
        list.setSearchText(text)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.clipsToBounds = true
        installSplit()
        installList()
        installSeparator()
        observeList()
    }

    private func installSplit() {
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
        // UIKit's automatic minimum can leave only 280 pt for contact content.
        split.minimumInspectorColumnWidth = 320
        split.minimumSecondaryColumnWidth = 0
        split.minimumPrimaryColumnWidth = 0
        split.maximumPrimaryColumnWidth = .greatestFiniteMagnitude
        split.traitOverrides.horizontalSizeClass = .regular
        if split.responds(to: #selector(UISplitViewController._setShowsSeparators(_:))) {
            split._setShowsSeparators(false)
        }
        let primary = UINavigationController(rootViewController: listColumn)
        // Keep focused search inside the list column, including when the detail is offscreen.
        primary.barContainerBehavior = .local
        split.setViewController(primary, for: .primary)

        configureDetail()
        let secondary = ChatDetailNavigationController(rootViewController: detail)
        secondary.barContainerBehavior = .local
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
    }

    private func installList() {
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
        guard let bar = listColumn.navigationController?.navigationBar else { return }
        bar.addSubview(selectBar)
        let trailing = selectBar.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -selectTrailingMargin)
        selectTrailing = trailing
        NSLayoutConstraint.activate([
            trailing,
            selectBar.topAnchor.constraint(equalTo: bar.topAnchor),
            selectBar.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            selectBar.widthAnchor.constraint(equalToConstant: 120)
        ])
    }

    private func installSeparator() {
        separator.backgroundColor = .opaqueSeparator
        separator.isUserInteractionEnabled = false
        separator.isHidden = true
        separator.translatesAutoresizingMaskIntoConstraints = false
        // UIKit reparents this column while presenting its inspector. Keep the divider
        // inside the column, outside the scrolling list, so its constraints stay attached.
        // Its trailing edge meets the detail. The list alone excludes the vertical
        // toolbar while closing; following that inset would separate the pane boundaries.
        listColumn.view.addSubview(separator)
        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalToConstant: 1),
            separator.trailingAnchor.constraint(equalTo: listColumn.view.trailingAnchor),
            separator.topAnchor.constraint(equalTo: listColumn.view.topAnchor),
            separator.bottomAnchor.constraint(equalTo: listColumn.view.bottomAnchor)
        ])
    }

    private func observeList() {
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
            dismissConversation()
        }
        list.onMultipleSelectionChange = { [weak self] count in
            self?.updateSelectionSummary(count)
        }
    }

    private func updateSelectionSummary(_ count: Int?) {
        if let count {
            if selectionSummary == nil {
                titleAligner.stop()
                if showsContact { hideContact() }
                detailNavigation?.popToRootViewController(animated: false)
                let summary = ConversationSelectionViewController()
                selectionSummary = summary
                split.setViewController(summary, for: .secondary)
                navigationItem.setRightBarButton(nil, animated: false)
                splitSidebar?.isHidden = true
            }
            selectionSummary?.showCount(count)
        } else if selectionSummary != nil {
            selectionSummary = nil
            split.setViewController(detailNavigation, for: .secondary)
            navigationItem.setRightBarButton(conversationIsSelected ? detailSizeItem : nil, animated: false)
        } else {
            return
        }
        separator.isHidden = !showsDetailColumn
        updateColumnGeometry()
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
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        titleAligner.stop()
        searchBarAligner.stop()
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
        searchBarAligner.list = list.view
        searchBarAligner.start()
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
            searchBarAligner.tick()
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
            view.layoutIfNeeded()
            titleAligner.stop()
            searchBarAligner.finish()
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
        sidebarTransition != nil || titleAligner.isActive || detailSizeTransition != nil
    }

    private func updateScrollIndicator(show: Bool = false) {
        if isMovingPanes || selectionSummary != nil {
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
        let usesOuterNavigationBar = navigationController?.isNavigationBarHidden == false
        let topInset = usesOuterNavigationBar ? -(navigationController?.navigationBar.bounds.height ?? 0) : 0
        if additionalSafeAreaInsets.top != topInset {
            additionalSafeAreaInsets.top = topInset
        }
        updateHingePosition()
        updateNavigationTitles()
        updateColumnGeometry()
        if !isMovingPanes {
            separator.isHidden = !showsDetailColumn || detailIsExpanded
        }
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
        setDetailTitle(detailTitle)
    }

    private func setDetailTitle(_ title: String?) {
        if showsContact, detail.navigationItem.title != title {
            hideContact()
        }
        guard detail.conversationTitle != title else { return }
        detail.conversationTitle = title
        // The title must exist before the opening animator captures its geometry.
        detail.updatePropertiesIfNeeded()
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

    private var expandedDetailWidth: CGFloat { fullWidth - view.safeAreaInsets.right }

    private func updateColumnGeometry() {
        let listWidth = splitListWidth
        let toolbarInset = view.safeAreaInsets.right
        list.separatorsExtendToTrailingEdge = !showsDetailColumn
        updateMessagesTrailingInset()
        let detailWidth = splitDetailWidth
        if detailSizeTransition == nil {
            messages.updatePaneWidth(detailIsExpanded ? expandedDetailWidth : detailWidth)
        }
        // Keep the offscreen detail at its settled width. In folded split view,
        // UIKit fits the columns into the two reserved display regions.
        let minimumSecondaryWidth = hingePosition == nil || !showsDetailColumn ? detailWidth : 0
        if split.minimumSecondaryColumnWidth != minimumSecondaryWidth {
            split.minimumSecondaryColumnWidth = minimumSecondaryWidth
        }
        let outgoingInset = !showsDetailColumn && detailConversationID != nil ? toolbarInset : 0
        let trailing = showsDetailColumn ? contactInspectorOffset : detailWidth + outgoingInset
        let primary = showsDetailColumn ? listWidth : max(0, view.bounds.width - toolbarInset + outgoingInset)
        let listInset = -outgoingInset
        if listTrailing.constant != listInset {
            listTrailing.constant = listInset
        }
        if let bar = listColumn.navigationController?.navigationBar {
            let occlusion = bar.reservedRegions(kind: .occlusion)
                .filter { $0.frame.intersects(bar.bounds) && $0.frame.maxX >= bar.bounds.maxX }
                .map { bar.bounds.maxX - $0.frame.minX }
                .max() ?? 0
            // The list inset can already exclude the vertical toolbar. Respect both
            // trailing boundaries without subtracting the same reserved region twice.
            selectTrailing?.constant = min(listInset - selectTrailingMargin, -occlusion)
        }
        if splitTrailing.constant != trailing {
            splitTrailing.constant = trailing
        }
        let minimumPrimary = showsDetailColumn ? min(sidebarWidth, listWidth) : primary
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
        AppInstrumentation.shared.measure("selection.title") { setDetailTitle(conversation.title) }
        AppInstrumentation.shared.measure("selection.messages") { messages.showConversation(id) }
        if isNewConversation {
            detailNavigation?.popToRootViewController(animated: conversationIsSelected && sidebarTransition == nil)
        }
        if !conversationIsSelected {
            // Lay out the native title while the already-sized detail column is still offscreen.
            searchBarAligner.tick()
            AppInstrumentation.shared.measure("selection.titleLayout") { detailNavigation?.layoutTitle() }
            AppInstrumentation.shared.measure("selection.messageLayout") { messages.prepareForPresentation() }
            startTitleAlignment(followingPane: sidebarTransition != nil || splitSidebar?.isHidden != false, handoff: .conversation)
        }
        if let sidebar = splitSidebar, sidebarTransition != nil || !sidebar.isHidden {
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
            AppInstrumentation.shared.measure("open.columns") { self.showConversation(id) }
            AppInstrumentation.shared.measure("open.layout") { self.view.layoutIfNeeded() }
            AppInstrumentation.shared.measure("open.titleLayout") { self.detailNavigation?.layoutTitle() }
        }
        animator.addCompletion { [weak self] _ in
            AppInstrumentation.shared.end(interval)
            self?.titleAligner.finish()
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

    private func startTitleAlignment(
        outgoing: Bool = false, followingPane: Bool = false, handoff: DetailTitleAligner.Handoff = .contact
    ) {
        if titleAligner.start(outgoing: outgoing, followingPane: followingPane, handoff: handoff) {
            updateScrollIndicator()
        }
    }

    private func showConversation(_ id: Conversation.ID) {
        detailConversationID = id
        messages.showConversation(id)
        conversationIsSelected = true
        if sidebarTransition == nil {
            AppInstrumentation.shared.measure("open.sidebarMode") { tabBarController?.sidebar.preferredLayout = .overlap }
        }
        updateScrollIndicator()
        separator.isHidden = false
        if detailNavigation?.transitionCoordinator == nil {
            AppInstrumentation.shared.measure("open.toolbar") { navigationItem.setRightBarButton(detailSizeItem, animated: false) }
        }
        AppInstrumentation.shared.measure("open.geometry") { updateColumnGeometry() }
    }

    private func toggleDetailSize() {
        guard conversationIsSelected else { return }
        titleAligner.stop()
        let expanded = !detailIsExpanded
        if hingePosition != nil {
            setDetailExpanded(expanded)
            return
        }
        searchBarAligner.list = list.view
        searchBarAligner.start()
        let transition = beginDetailResize()
        updateScrollIndicator()
        updateNavigationTitles()
        separator.isHidden = false
        let interval = AppInstrumentation.shared.begin(
            "transition.detailSize", animation: true, input: ["expanded": "\(expanded)"]
        )
        animatePaneResize {
            self.setDetailExpanded(expanded)
            self.messages.resizeBubbles(toPaneWidth: expanded ? self.expandedDetailWidth : self.splitDetailWidth)
            self.view.layoutIfNeeded()
        } completion: { [weak self] finished in
            AppInstrumentation.shared.end(interval)
            guard let self, detailSizeTransition == transition else { return }
            finishDetailResize()
            searchBarAligner.finish()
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

    /// Starts resizing the detail pane with its bubbles and returns the resize's identity, so a
    /// completion can tell whether a later resize replaced it.
    private func beginDetailResize() -> UUID {
        messages.beginBubbleResize()
        let transition = UUID()
        detailSizeTransition = transition
        return transition
    }

    /// Settles the columns, titles and scroll indicator once the current resize ends.
    private func finishDetailResize() {
        detailSizeTransition = nil
        messages.finishBubbleResize()
        updateColumnGeometry()
        updateNavigationTitles()
        updateScrollIndicator()
    }

    /// The curve shared by the detail size and contact inspector slides.
    private func animatePaneResize(_ animations: @escaping () -> Void, completion: @escaping (Bool) -> Void) {
        UIView.animate(
            withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction],
            animations: animations, completion: completion
        )
    }

    /// Shows the detail size control in the vertical toolbar.
    private func showDetailSizeControl() {
        navigationItem.setRightBarButton(detailSizeItem, animated: false)
        navigationController?.setNeedsUpdateOfVerticalBarConfiguration()
    }

    private func updateDetailSizeButton() {
        setNeedsUpdateProperties()
        // Keep the control in sync with the pane inside the current animation transaction.
        updatePropertiesIfNeeded()
    }

    override func updateProperties() {
        super.updateProperties()
        let imageName = detailIsExpanded
            ? "arrow.down.right.and.arrow.up.left"
            : "arrow.up.left.and.arrow.down.right"
        detailSizeButton.image = UIImage(systemName: imageName)
        detailSizeButton.accessibilityLabel = detailIsExpanded ? "Show Conversations" : "Expand Conversation"
    }

    /// The sidebar, unless Chat uses bottom tabs.
    private var splitSidebar: UITabBarController.Sidebar? {
        guard let sidebar = tabBarController?.sidebar, sidebar.preferredPlacement != .tabBar else { return nil }
        return sidebar
    }

    private func closeConversation() {
        titleAligner.stop()
        pendingConversation = nil
        // The opening sidebar clears the conversation as it moves.
        if !openTiledSidebar() {
            dismissConversation()
        }
    }

    /// Returns whether a hidden sidebar started to open.
    @discardableResult
    private func openTiledSidebar() -> Bool {
        guard let sidebar = splitSidebar, sidebar.isHidden else { return false }
        sidebar.preferredLayout = .tile
        sidebar.isHidden = false
        return true
    }

    private func dismissConversation() {
        pendingConversation = nil
        clearConversation()
        hideDetail()
    }

    private func clearConversation() {
        titleAligner.stop()
        list.clearSelection()
        conversationIsSelected = false
        detailSizeTransition = nil
        messages.finishBubbleResize()
        updateScrollIndicator()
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
        dismissConversation()
        if let id, let conversation = messageSession.conversation(withID: id) {
            list.selectConversation(id)
            setDetailTitle(conversation.title)
            showConversation(id)
            messages.restoreScrollPosition(scrollPosition)
            navigationItem.setRightBarButton(detailSizeItem, animated: false)
        }
    }

    func refreshRestoredDetailToolbar() {
        DispatchQueue.main.async { [weak self] in
            guard let self, conversationIsSelected, detailNavigation?.topViewController === detail else { return }
            navigationItem.setRightBarButton(nil, animated: false)
            showDetailSizeControl()
        }
    }

    private func hideDetail() {
        detailNavigation?.popToRootViewController(animated: false)
        detailConversationID = nil
        setDetailTitle(nil)
        messages.showConversation(nil)
        // Keep the divider opaque with the moving list edge until dismissal finishes,
        // including when the sidebar reverses to open another conversation.
        separator.isHidden = !showsDetailColumn
        updateColumnGeometry()
    }

    var isContactVisible: Bool { showsContact }

    func restoreContact(named name: String) {
        guard !showsContact else { return }
        showContact(named: name)
    }

    /// Shows the contact beside the conversation, as Messages does with its inspector column.
    private func showContact(named name: String) {
        let contact = ContactDetailViewController(name: name) { [weak self] in
            self?.hideContact()
        }
        showsContact = true
        navigationItem.setRightBarButton(nil, animated: false)
        navigationController?.setNeedsUpdateOfVerticalBarConfiguration()
        searchBarAligner.list = list.view
        searchBarAligner.start(contact: true)
        split.setViewController(UINavigationController(rootViewController: contact), for: .inspector)
        contactEndedExpansion = detailIsExpanded
        guard detailIsExpanded, hingePosition == nil else {
            setDetailExpanded(false)
            startTitleAlignment(followingPane: true)
            let previousTrailingEdge = messages.trailingEdge
            split.show(.inspector)
            updateMessagesTrailingInset()
            view.layoutIfNeeded()
            messages.animateTrailingEdge(from: previousTrailingEdge)
            return
        }
        // Swap the expansion's leading offset for a hidden list, then show the inspector past the
        // trailing edge so the conversation keeps its width. Both steps look identical to the expanded
        // conversation, and UIKit would animate them as sliding columns, so a zero duration settles
        // them. Bringing the split's trailing edge back then slides the inspector in while the
        // conversation narrows from its trailing edge.
        titleAligner.stop()
        let transition = beginDetailResize()
        UIView.animate(withDuration: 0) {
            self.split.hide(.primary)
            self.setDetailExpanded(false)
            self.split.show(.inspector)
            self.updateColumnGeometry()
            self.view.layoutIfNeeded()
            _ = self.moveContactInspectorOffscreen()
            self.setContactToolbarMargin(true)
            self.view.layoutIfNeeded()
        }
        startTitleAlignment(followingPane: true)
        animateContactInspector(transition, offset: 0, toolbarMargin: false, paneWidth: splitDetailWidth)
    }

    /// Keeps the conversation clear of the vertical toolbar's safe area, which the inspector takes
    /// from it, so the conversation does not widen as the contact starts or finishes sliding.
    private func setContactToolbarMargin(_ visible: Bool) {
        let inset = visible ? view.safeAreaInsets.right : 0
        if detailNavigation?.additionalSafeAreaInsets.right != inset {
            detailNavigation?.additionalSafeAreaInsets.right = inset
        }
        updateMessagesTrailingInset()
    }

    /// Outgoing bubbles reach the vertical toolbar's safe area, which already separates them from
    /// the screen edge. Beside the contact, they keep the leading margin instead, as in Messages.
    private func updateMessagesTrailingInset() {
        // Native inspector layout can run before isShowing reflects its requested state.
        // The manual expanded transition swaps columns itself and needs their actual state.
        let inspectorShown = detailSizeTransition == nil ? showsContact : split.isShowing(.inspector)
        let contactBesideMessages = inspectorShown
            && (detailNavigation?.additionalSafeAreaInsets.right ?? 0) == 0
        messages.setVerticalToolbarVisible(
            view.safeAreaInsets.right > 0 && tabBarController?.sidebar.isAvailable == true && !contactBesideMessages
        )
    }

    /// Slides the contact inspector, which stays at the split's trailing edge, by moving that edge,
    /// so the conversation narrows or widens as the contact enters or leaves.
    private func animateContactInspector(
        _ transition: UUID, offset: CGFloat, toolbarMargin: Bool, paneWidth: CGFloat,
        completion: (() -> Void)? = nil
    ) {
        animatePaneResize {
            self.contactInspectorOffset = offset
            self.updateColumnGeometry()
            self.resizeContactInspector()
            self.setContactToolbarMargin(toolbarMargin)
            self.messages.resizeBubbles(toPaneWidth: paneWidth)
            self.view.layoutIfNeeded()
        } completion: { [weak self] _ in
            guard let self, detailSizeTransition == transition else { return }
            completion?()
            finishDetailResize()
        }
    }

    private func hideContact() {
        searchBarAligner.start(contact: true)
        showsContact = false
        let restoresExpansion = contactEndedExpansion && conversationIsSelected
        contactEndedExpansion = false
        if restoresExpansion && hingePosition == nil {
            // The reverse: push the split's trailing edge out until the inspector is off screen so the contact
            // slides away while the conversation widens, then return to the expanded layout, which
            // looks identical, without animating it.
            titleAligner.stop()
            let transition = beginDetailResize()
            var offscreen: CGFloat = 0
            UIView.animate(withDuration: 0) {
                offscreen = self.moveContactInspectorOffscreen()
                self.contactInspectorOffset = 0
                self.updateColumnGeometry()
                self.resizeContactInspector()
                self.view.layoutIfNeeded()
            }
            startTitleAlignment(followingPane: true)
            animateContactInspector(transition, offset: offscreen, toolbarMargin: true, paneWidth: expandedDetailWidth) {
                UIView.animate(withDuration: 0) {
                    self.setContactToolbarMargin(false)
                    self.split.hide(.inspector)
                    self.split.show(.primary)
                    self.contactInspectorOffset = 0
                    self.setDetailExpanded(true)
                    self.separator.isHidden = true
                    self.view.layoutIfNeeded()
                }
            }
        } else {
            startTitleAlignment(followingPane: true)
            let previousTrailingEdge = messages.trailingEdge
            split.hide(.inspector)
            updateMessagesTrailingInset()
            if restoresExpansion {
                setDetailExpanded(true)
            }
            updatePrimaryColumnVisibility()
            view.layoutIfNeeded()
            messages.animateTrailingEdge(from: previousTrailingEdge)
        }
        if conversationIsSelected, detailNavigation?.topViewController === detail {
            showDetailSizeControl()
        }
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
        _ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool
    ) {
        guard navigationController === detailNavigation else { return }
        updateDetailBarContainer(for: viewController)
    }

    private func updateDetailBarContainer(for viewController: UIViewController) {
        guard let detailNavigation else { return }
        // Only the detail's title bar changes ownership on push and pop. The outer
        // controller must keep forwarding size controls to the vertical toolbar.
        let behavior: UIBarContainerBehavior = viewController === detail ? .local : .automatic
        if detailNavigation.barContainerBehavior != behavior {
            detailNavigation.barContainerBehavior = behavior
            detailNavigation.setNeedsUpdateOfVerticalBarConfiguration()
        }
    }

    func navigationController(
        _ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool
    ) {
        guard navigationController === detailNavigation else { return }
        // Reapply the actual destination after an interactive transition is cancelled.
        updateDetailBarContainer(for: viewController)
        guard viewController === detail, conversationIsSelected else { return }
        showDetailSizeControl()
    }

    /// Yields to `messagesMinimumWidth` during sidebar transitions.
    private func messagesLeading(to content: UILayoutGuide) -> NSLayoutConstraint {
        let leading = messages.view.leadingAnchor.constraint(equalTo: content.leadingAnchor)
        leading.priority = .required - 1
        return leading
    }

    private func configureDetail() {
        detail.onShowContact = { [weak self] name in
            // Let a contact slide finish before reversing it.
            guard let self, detailSizeTransition == nil else { return }
            // Tapping the title again closes the contact, as in Messages.
            if showsContact {
                hideContact()
            } else {
                showContact(named: name)
            }
        }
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
            // The title is the glass capsule, so track its leading edge rather than the name inside it.
            guard let self, detailTitle != nil else { return nil }
            return detail.navigationItem.titleView as? ConversationTitleButton
        }
        probe.track("title.content") { [weak self] in
            self?.detail.navigationItem.titleView?.subviews.first { $0 is UIStackView }
        }
        probe.track("detail") { [weak self] in self?.messages.view }
        probe.track("composer") { [weak self] in self?.messages.composer }
        probe.track("select") { [weak self] in self?.list.selectBar }
        probe.track("select.label") { [weak self] in
            self.flatMap { label(in: $0.list.selectBar, text: "Select") }
        }
        probe.trackGroup("message.") { [weak self] in self?.messages.visibleBubbles() ?? [] }
        probe.trackGroup("text.") { [weak self] in self?.messages.visibleBubbleTexts() ?? [] }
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
            "contactShown": "\(showsContact)",
            "titleAlignmentActive": "\(titleAligner.isActive)",
            "sidebar": tabBarController.map { $0.sidebar.isHidden ? "hidden" : "visible" } ?? "unavailable",
        ]
    }

    func toggleRowForTesting(_ row: Int) {
        list.toggleSelection(at: IndexPath(item: row, section: 0))
    }

    func typeForTesting(_ text: String) {
        messages.composer.insertTextForTesting(text)
    }

    func toggleContactForTesting() {
        (detail.navigationItem.titleView as? UIButton)?.sendActions(for: .primaryActionTriggered)
    }

    func toggleDetailSizeForTesting() {
        toggleDetailSize()
    }

    func scrollMessagesForTesting(toMessageAt index: Int) {
        messages.scrollForTesting(toMessageAt: index)
    }

    func scrollMessagesToOldestForTesting() {
        messages.scrollToOldestForTesting()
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
