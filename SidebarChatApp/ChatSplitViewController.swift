import AnimationTesting
import UIKit
import UIKitCorePrivate

final class ChatSplitViewController: UIViewController, UINavigationControllerDelegate {
    let searchBarAligner = SearchBarAligner()
    let split = UISplitViewController(style: .doubleColumn)
    let listColumn = ChatListColumnViewController()
    /// A deselected conversation stays in the detail pane until it slides out.
    /// During reversal the next selection can already be waiting for the sidebar.
    struct ConversationSelection {
        var detailID: Conversation.ID?
        var pendingID: Conversation.ID?
        var isSelected = false

        var selectedID: Conversation.ID? { isSelected ? detailID : pendingID }
    }

    var selection = ConversationSelection()
    var detailTitle: String? {
        selection.detailID.flatMap { messageSession.conversation(withID: $0)?.title }
    }
    let separator = ConversationDividerLine()
    let dividerHandle = ConversationDividerHandle()
    var divider = DividerInteraction()
    /// Whether the window is changing size, when UIKit can briefly clamp the list column.
    private(set) var isTransitioningSize = false

    lazy var list = ChatListViewController(presentation: .split, messageSession: messageSession)
    private let edgeScrollIndicator = ChatEdgeScrollIndicator()
    let messages: ChatMessagesViewController
    let detail = ChatDetailViewController()
    private(set) lazy var detailNavigation: ChatDetailNavigationController = {
        let navigation = ChatDetailNavigationController(rootViewController: detail)
        navigation.barContainerBehavior = .local
        navigation.delegate = self
        return navigation
    }()
    lazy var titleAligner = DetailTitleAligner(
        geometry: { [weak self] in
            guard let self, let window = view.window else { return nil }
            return .init(
                navigationBar: detailNavigation.navigationBar,
                listColumn: listColumn.view,
                list: list.view,
                pane: messages.view,
                window: window
            )
        },
        onSettle: { [weak self] in self?.updateScrollIndicator() }
    )
    private(set) var detailIsExpanded = false
    lazy var messagesMinimumWidth = messages.view.widthAnchor.constraint(
        greaterThanOrEqualToConstant: 0
    )
    private(set) var detailSizeTransition: UUID?
    private lazy var splitLeading = split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor)
    private lazy var splitTrailing = split.view.trailingAnchor.constraint(
        equalTo: view.trailingAnchor
    )
    private lazy var listTrailing = list.view.trailingAnchor.constraint(
        equalTo: listColumn.view.trailingAnchor
    )
    private var selectTrailing: NSLayoutConstraint?
    private static let paneTransitionDuration: TimeInterval = 0.3
    private let selectTrailingMargin: CGFloat = 20
    /// UIKit moves the tiled sidebar with a critically damped spring of stiffness 341,
    /// which is a 0.34 s perceptual duration.
    private let sidebarSpringDuration: TimeInterval = 0.34
    var hingePosition: CGFloat?
    private lazy var expansionButton: UIBarButtonItem = {
        let action = UIAction { [weak self] _ in self?.toggleDetailExpansion() }
        guard traitCollection.userInterfaceIdiom == .pad else {
            return UIBarButtonItem(image: nil, primaryAction: action)
        }
        // Keep the bar's glass and a single image view. Replacing the bar item's
        // symbol directly can fade both arrows out while the pane is moving.
        let button = UIButton(type: .custom)
        // The navigation bar adds 4 pt on each side for the circular glass.
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 36),
            button.heightAnchor.constraint(equalToConstant: 36)
        ])
        button.tintColor = .label
        button.setPreferredSymbolConfiguration(.init(pointSize: 20, weight: .medium), forImageIn: .normal)
        button.addAction(action, for: .touchUpInside)
        return UIBarButtonItem(customView: button)
    }()
    var selectionSummary = SelectionSummary()
    var showsDetailColumn: Bool { selection.isSelected || hasSelectionSummary }
    var isConversationOnTop: Bool {
        selection.isSelected && detailNavigation.topViewController === detail
    }

    struct ContactOrigin {
        let wasExpanded: Bool
        var restoreSidebar: Bool
    }

    var contactOrigin: ContactOrigin? {
        didSet {
            (detail.navigationItem.titleView as? ConversationTitleButton)?.showsContact = showsContact
        }
    }
    var showsContact: Bool { contactOrigin != nil }

    /// How far the split extends past the trailing edge while the contact inspector slides in or out
    /// beside an expanded conversation.
    var contactInspectorOffset: CGFloat = 0
    /// The detail size control, hidden while the contact inspector narrows the conversation.
    var expansionItem: UIBarButtonItem? {
        showsContact || hasSelectionSummary ? nil : expansionButton
    }
    var sidebarTransition: UUID?
    private var allowsSidebarButtonOverride = false
    private var nativeSidebarAction: (item: UIBarButtonItem, action: UIAction?)?
    private lazy var openTiledSidebarAction = UIAction { [weak self] _ in
        self?.openTiledSidebar()
    }
    private lazy var sidebarRowTapControl = SidebarTransitionRowTapControl(chat: self)

    let messageSession: ChatMessageSession

    init(messageSession: ChatMessageSession) {
        self.messageSession = messageSession
        messages = ChatMessagesViewController(presentation: .split, messageSession: messageSession)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.clipsToBounds = true
        installSplit()
        installList()
        installDivider()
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
        split.minimumInspectorColumnWidth = ChatColumnLayout.minimumInspectorWidth
        split.minimumSecondaryColumnWidth = 0
        split.minimumPrimaryColumnWidth = 0
        split.maximumPrimaryColumnWidth = .greatestFiniteMagnitude
        split.traitOverrides.horizontalSizeClass = .regular
        if split.responds(to: #selector(UISplitViewController._setShowsSeparators(_:))) {
            split._setShowsSeparators(false)
        }
        let primary = UINavigationController(rootViewController: listColumn)
        primary.barContainerBehavior = .local
        split.setViewController(primary, for: .primary)

        configureDetail()
        split.setViewController(detailNavigation, for: .secondary)

        addChild(split)
        split.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(split.view)
        // Extend every column under the status bar. The local navigation bars
        // use the safe area to position their controls.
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
        list.installSelectionControls(in: listColumn)
        guard list.usesSelectionToolbar else { return }
        // The detail exits behind the toolbar. Keep Select anchored to the visible list edge.
        let selectBar = list.selectBar
        guard let bar = listColumn.navigationController?.navigationBar else { return }
        bar.addSubview(selectBar)
        let trailing = selectBar.trailingAnchor.constraint(
            equalTo: bar.trailingAnchor,
            constant: -selectTrailingMargin
        )
        selectTrailing = trailing
        NSLayoutConstraint.activate([
            trailing,
            selectBar.topAnchor.constraint(equalTo: bar.topAnchor),
            selectBar.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            selectBar.widthAnchor.constraint(equalToConstant: 120)
        ])
    }

    private func observeList() {
        list.onListDragBegan = { [weak self] in
            guard let self, selection.isSelected, !isMovingPanes else { return }
            list.collectionView.showsVerticalScrollIndicator = true
        }
        list.onScroll = { [weak self] in
            guard let self, !selection.isSelected else { return }
            updateScrollIndicator(show: true)
        }
        messages.onScroll = { [weak self] in
            guard let self, isConversationOnTop else { return }
            updateScrollIndicator(show: true)
        }

        list.onConversationSelectionChange = { [weak self] id in
            if let id {
                self?.openConversation(id)
            } else {
                self?.closeConversation()
            }
        }
        list.onDeleteConversations = { [weak self] ids in
            guard let self,
                  let selected = selection.selectedID,
                  ids.contains(selected) else { return }
            closeConversationImmediately()
        }
        observeSelectionMode()
        list.onSearchPresentationChange = { [weak self] active in
            self?.updateListBarContainer(searchIsActive: active)
        }
    }

    /// Lets UIKit present focused search in the split's toolbar, centered above the keyboard
    /// as in Messages. That toolbar spans the split view, which extends past the window while
    /// the detail waits offscreen, so the list keeps its own toolbar there and otherwise.
    private func updateListBarContainer(searchIsActive: Bool) {
        // Focused search includes a close button and no longer uses the resting field width.
        if searchIsActive { searchBarAligner.stop() }
        guard list.usesSelectionToolbar, let primary = listColumn.navigationController else { return }
        let behavior: UIBarContainerBehavior = searchIsActive
            && showsDetailColumn ? .automatic : .local
        guard primary.barContainerBehavior != behavior else { return }
        primary.barContainerBehavior = behavior
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        allowsSidebarButtonOverride = true
        updateNavigationTitles()
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        clearRetainedConversationIfTiledInPortrait()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        allowsSidebarButtonOverride = false
        updateNavigationTitles()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let window = view.window {
            sidebarRowTapControl.frame = window.bounds
            sidebarRowTapControl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.addSubview(sidebarRowTapControl)
        }
        updateScrollIndicator()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        finishSelectionToolbarTransition()
        titleAligner.stop()
        searchBarAligner.stop()
        sidebarRowTapControl.removeFromSuperview()
        edgeScrollIndicator.detach()
    }

    var isMovingPanes: Bool {
        sidebarTransition != nil
            || titleAligner.blocksDividerDrag
            || detailSizeTransition != nil
            || selectionSummary.isTransitioning
    }

    func updateScrollIndicator(show: Bool = false) {
        // Transitions start and end here, which is also when the divider stops or starts resizing.
        updateListResizing()
        if isMovingPanes || hasSelectionSummary {
            edgeScrollIndicator.detach()
            list.collectionView.showsVerticalScrollIndicator = false
            messages.collectionView.showsVerticalScrollIndicator = false
            return
        }
        let visible = selection.isSelected ? messages.collectionView : list.collectionView
        if let visible {
            edgeScrollIndicator.update(visible, show: show)
        }
    }

    // An expansion item in the outer bar makes UIKit route accessibility hits
    // on Select to that bar when the columns share its row.
    var expansionHost: UINavigationItem {
        traitCollection.userInterfaceIdiom == .pad ? detail.navigationItem : navigationItem
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The two columns own their navigation bars and share the top row.
        let usesOuterNavigationBar = navigationController?.isNavigationBarHidden == false
        let topInset = usesOuterNavigationBar
            ? -(navigationController?.navigationBar.bounds.height ?? 0)
            : 0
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

    func updateNavigationTitles() {
        let group = tabBarController.flatMap { tabs in
            allowsSidebarButtonOverride
                && tabs.sidebar.isAvailable && tabs.sidebar.isHidden
                ? sidebarToggleBarButtonItemGroup(for: tabs)
                : nil
        }
        if listColumn.navigationItem.leadingItemGroups.first !== group {
            // UIKit shares the standard button with other navigation bars.
            if let original = nativeSidebarAction {
                original.item.primaryAction = original.action
            }
            nativeSidebarAction = nil
            if traitCollection.userInterfaceIdiom != .pad, let item = group?.barButtonItems.first {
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

    var columnLayout: ChatColumnLayout {
        // Keep the full list width as it slides offscreen. UIKit can otherwise shrink
        // the primary column mid-expansion and change the leading offset at completion.
        let offscreenWidth = detailIsExpanded && traitCollection.userInterfaceIdiom == .pad
            ? split.primaryColumnWidth : nil
        return ChatColumnLayout(
            fullWidth: conversationSidebarLayout == .tile
                ? view.bounds.width : (view.window?.bounds.width ?? view.bounds.width),
            hingePosition: hingePosition,
            toolbarInset: view.safeAreaInsets.right,
            boundsWidth: view.bounds.width,
            showsDetailColumn: showsDetailColumn,
            offscreenDividerWidth: selectionSummary.isTransitioning
                ? separator.bounds.width
                : (selection.detailID != nil ? 0 : nil),
            // The summary has no fixed message layout. Keeping its old secondary minimum
            // can briefly collapse the primary column as UIKit replaces the conversation.
            hasSelectionSummary: hasSelectionSummary,
            contactInspectorOffset: contactInspectorOffset,
            listFraction: divider.savedWidth.fraction,
            allowsListResize: allowsListResize,
            draggedWidth: allowsListResize ? divider.draggedWidth : offscreenWidth,
            keepsDividerWidth: showsDetailColumn
                && hingePosition == nil
                && (divider.savedWidth.isPinned || hasSelectionSummary || resizesBesideContact)
        )
    }

    // Pin the list to the drag width so the inspector can keep its share of the secondary space.
    private var resizesBesideContact: Bool {
        showsContact && isLandscapePad && !detailIsExpanded && split.isShowing(.primary)
    }

    /// Both a conversation and the selection count support resizing once the split settles.
    var allowsListResize: Bool {
        showsDetailColumn
            && !detailIsExpanded
            && hingePosition == nil
            && (!showsContact || resizesBesideContact)
            && contactInspectorOffset == 0
            && !isMovingPanes
            && !isTransitioningSize
            && view.window != nil
    }

    override func viewWillTransition(
        to size: CGSize,
        with coordinator: any UIViewControllerTransitionCoordinator
    ) {
        super.viewWillTransition(to: size, with: coordinator)
        isTransitioningSize = true
        updateListResizing()
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.isTransitioningSize = false
            self?.adaptSidebarAfterResize()
            self?.updateContactListVisibility()
            self?.updateListResizing()
        }
    }

    private func updateHingePosition() {
        let position = view.reservedRegions(kind: .division)
            .map(\.frame)
            .first {
                $0.height > $0.width && $0.midX > view.bounds.minX && $0.midX < view.bounds.maxX
            }?
            .midX
        guard hingePosition != position else { return }
        hingePosition = position
        guard selection.isSelected else { return }
        endBubbleResize()
        updateColumnGeometry()
        updatePrimaryColumnVisibility()
    }

    func updatePrimaryColumnVisibility() {
        separator.isHidden = detailIsExpanded
        if hingePosition != nil && detailIsExpanded {
            split.hide(.primary)
        } else {
            split.show(.primary)
        }
    }

    /// Each split width setter lays out the columns synchronously. Preserve this order.
    func updateColumnGeometry() {
        if !allowsListResize { cancelDividerDrag() }
        list.separatorsExtendToTrailingEdge = !showsDetailColumn
        updateMessagesTrailingInset()
        let layout = columnLayout
        if detailSizeTransition == nil && !hasSelectionSummary {
            messages.updatePaneWidth(
                detailIsExpanded ? layout.expandedDetailWidth : layout.splitDetailWidth
            )
        }
        // Lock the offscreen list before relaxing the secondary minimum. Each setter
        // lays out immediately, so an unconstrained list can briefly crush the message rows.
        if detailIsExpanded, traitCollection.userInterfaceIdiom == .pad,
           split.maximumPrimaryColumnWidth != layout.maximumPrimaryWidth {
            split.maximumPrimaryColumnWidth = layout.maximumPrimaryWidth
        }
        if split.minimumSecondaryColumnWidth != layout.minimumSecondaryWidth {
            split.minimumSecondaryColumnWidth = layout.minimumSecondaryWidth
        }
        if listTrailing.constant != layout.listTrailing {
            listTrailing.constant = layout.listTrailing
        }
        if let bar = listColumn.navigationController?.navigationBar {
            let occlusion = bar.reservedRegions(kind: .occlusion)
                .filter { $0.frame.intersects(bar.bounds) && $0.frame.maxX >= bar.bounds.maxX }
                .map { bar.bounds.maxX - $0.frame.minX }
                .max() ?? 0
            // The list inset can already exclude the vertical toolbar. Respect both
            // trailing boundaries without subtracting the same reserved region twice.
            selectTrailing?.constant = min(layout.listTrailing - selectTrailingMargin, -occlusion)
        }
        if splitTrailing.constant != layout.splitTrailing {
            splitTrailing.constant = layout.splitTrailing
        }
        if layout.keepsDividerWidth, split.maximumPrimaryColumnWidth != layout.maximumPrimaryWidth {
            split.maximumPrimaryColumnWidth = layout.maximumPrimaryWidth
        }
        if split.minimumPrimaryColumnWidth != layout.minimumPrimaryWidth {
            split.minimumPrimaryColumnWidth = layout.minimumPrimaryWidth
        }
        if split.maximumPrimaryColumnWidth != layout.maximumPrimaryWidth {
            split.maximumPrimaryColumnWidth = layout.maximumPrimaryWidth
        }
        if split.preferredPrimaryColumnWidth != layout.listWidth {
            split.preferredPrimaryColumnWidth = layout.listWidth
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
        updateDivider(for: layout)
    }

    private func openConversation(_ id: Conversation.ID) {
        guard let conversation = messageSession.conversation(withID: id) else { return }
        let hidesSidebar = hidesSidebarForDetail
        prepareConversationDetail(conversation, hidesSidebar: hidesSidebar)
        if let sidebar = splitSidebar, hidesSidebar || (sidebarTransition != nil && sidebar.isHidden) {
            selection.pendingID = id
            if !sidebar.isHidden { sidebar.isHidden = true }
        } else if selection.isSelected {
            showConversation(id)
        } else {
            animateConversationOpening(conversation)
        }
    }

    private func prepareConversationDetail(_ conversation: Conversation, hidesSidebar: Bool) {
        let id = conversation.id
        interruptSummaryDismissal()
        if hidesSidebar, sidebarTransition != nil, splitSidebar?.preferredLayout == .tile {
            // Resolve the list-only geometry before UIKit reverses the sidebar. Dropping the
            // outgoing inset narrows the column but not the list. Animate it with UIKit's
            // sidebar spring so the list stays inside its column instead of being clipped.
            selection.detailID = nil
            UIView.animate(springDuration: sidebarSpringDuration, bounce: 0) {
                self.updateColumnGeometry()
                self.view.layoutIfNeeded()
            }
        }
        let isNewConversation = selection.detailID != id
        selection.detailID = id
        AppInstrumentation.shared.measure("selection.title") { setDetailTitle(conversation.title) }
        AppInstrumentation.shared.measure("selection.messages") { messages.showConversation(id) }
        if isNewConversation {
            detailNavigation.popToRootViewController(
                animated: selection.isSelected && sidebarTransition == nil
            )
        }
        // Install the expansion control before the columns start moving.
        if detailNavigation.transitionCoordinator == nil {
            AppInstrumentation.shared.measure("open.toolbar") {
                expansionHost.setRightBarButton(
                    expansionItem,
                    animated: false
                )
            }
        }
        if !selection.isSelected {
            // Lay out the native title while the already-sized detail column is still offscreen.
            searchBarAligner.tick()
            AppInstrumentation.shared.measure("selection.titleLayout") {
                detailNavigation.layoutTitle()
            }
            AppInstrumentation.shared.measure("selection.messageLayout") {
                messages.layoutMessagesBeforeOpening()
            }
            startTitleAlignment(
                followingPane: sidebarTransition != nil || !hidesSidebar,
                handoff: .conversation
            )
        }
    }

    private func animateConversationOpening(_ conversation: Conversation) {
        let id = conversation.id
        let interval = AppInstrumentation.shared.begin(
            ChatEvent.open.signpost,
            animation: true,
            input: ["conversation": conversation.title]
        )
        #if ANIMATION_TESTING_DEFECTS
        ExperimentalDefects.didBeginOpening(messages: messages)
        #endif
        let animator = UIViewPropertyAnimator.runningPropertyAnimator(
            withDuration: Self.paneTransitionDuration,
            delay: 0,
            options: [.curveEaseInOut, .allowUserInteraction]
        ) {
            AppInstrumentation.shared.measure("open.columns") { self.showConversation(id) }
            AppInstrumentation.shared.measure("open.layout") { self.view.layoutIfNeeded() }
            AppInstrumentation.shared.measure("open.titleLayout") {
                self.detailNavigation.layoutTitle()
            }
        }
        animator.addCompletion { [weak self] _ in
            AppInstrumentation.shared.end(interval)
            self?.titleAligner.finishOpening()
            self?.updateScrollIndicator()
            #if ANIMATION_TESTING_DEFECTS
            if let self {
                ExperimentalDefects.didFinishOpening(messages: messages) { [weak self] in
                    self?.list.setSelectedConversation(id)
                    self?.showConversation(id)
                }
            }
            #endif
        }
        // Scenarios can take over this running animator; otherwise nothing changes.
        AppInstrumentation.animators.adopt(animator, name: ChatEvent.open.name)
    }

    func startTitleAlignment(
        outgoing: Bool = false,
        followingPane: Bool = false,
        handoff: DetailTitleAligner.Handoff = .contact
    ) {
        if titleAligner.start(outgoing: outgoing, followingPane: followingPane, handoff: handoff) {
            updateScrollIndicator()
        }
    }

    func showConversation(_ id: Conversation.ID) {
        selection.detailID = id
        messages.showConversation(id)
        selection.isSelected = true
        if sidebarTransition == nil {
            AppInstrumentation.shared.measure("open.sidebarMode") {
                tabBarController?.sidebar.preferredLayout = conversationSidebarLayout
            }
        }
        updateScrollIndicator()
        separator.isHidden = false
        AppInstrumentation.shared.measure("open.geometry") { updateColumnGeometry() }
    }

    func toggleDetailExpansion() {
        guard selection.isSelected else { return }
        // Keep the live title on the pane during a resize, including a reversal.
        if traitCollection.userInterfaceIdiom == .pad && hingePosition == nil {
            startTitleAlignment(followingPane: true, handoff: .resize)
        } else {
            titleAligner.stop()
        }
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
            ChatEvent.detailSize.signpost,
            animation: true,
            input: ["expanded": "\(expanded)"]
        )
        animatePaneResize {
            self.setDetailExpanded(expanded)
            self.messages.resizeBubbles(
                toPaneWidth: expanded
                    ? self.columnLayout.expandedDetailWidth
                    : self.columnLayout.splitDetailWidth
            )
            self.view.layoutIfNeeded()
        } completion: { [weak self] finished in
            AppInstrumentation.shared.end(interval)
            guard let self, detailSizeTransition == transition else { return }
            finishDetailResize()
            searchBarAligner.finish()
            if finished && selection.isSelected {
                separator.isHidden = expanded
            }
        }
    }

    func setDetailExpanded(_ expanded: Bool) {
        guard expanded != detailIsExpanded else { return }
        detailIsExpanded = expanded
        updateColumnGeometry()
        updateExpansionButton()
        if hingePosition != nil {
            updatePrimaryColumnVisibility()
        }
    }

    /// Starts resizing the detail pane with its bubbles and returns the resize's identity, so a
    /// completion can tell whether a later resize replaced it.
    func beginDetailResize() -> UUID {
        stopDividerReturn()
        messages.beginBubbleResize()
        let transition = UUID()
        detailSizeTransition = transition
        return transition
    }

    private func endBubbleResize() {
        detailSizeTransition = nil
        messages.finishBubbleResize()
    }

    /// Settles the columns, titles and scroll indicator once the current resize ends.
    func finishDetailResize() {
        endBubbleResize()
        updateColumnGeometry()
        updateNavigationTitles()
        updateScrollIndicator()
    }

    /// The curve shared by the detail size and contact inspector slides.
    func animatePaneResize(
        withSidebar: Bool = false,
        _ animations: @escaping () -> Void,
        completion: @escaping (Bool) -> Void
    ) {
        let options: UIView.AnimationOptions = [.beginFromCurrentState, .allowUserInteraction]
        if withSidebar {
            UIView.animate(
                springDuration: sidebarSpringDuration,
                bounce: 0,
                options: options,
                animations: animations,
                completion: completion
            )
            return
        }
        UIView.animate(
            withDuration: Self.paneTransitionDuration,
            delay: 0,
            options: options.union(.curveEaseInOut),
            animations: animations,
            completion: completion
        )
    }

    /// Restores the expansion control after returning to the conversation.
    func showExpansionButton() {
        expansionHost.setRightBarButton(expansionItem, animated: false)
        navigationController?.setNeedsUpdateOfVerticalBarConfiguration()
    }

    private func updateExpansionButton() {
        setNeedsUpdateProperties()
        // Keep the control in sync with the pane inside the current animation transaction.
        updatePropertiesIfNeeded()
    }

    override func updateProperties() {
        super.updateProperties()
        let imageName = detailIsExpanded
            ? "arrow.down.right.and.arrow.up.left"
            : "arrow.up.left.and.arrow.down.right"
        let image = UIImage(systemName: imageName)
        let label = detailIsExpanded ? "Show Conversations" : "Expand Conversation"
        if let button = expansionButton.customView as? UIButton {
            button.setImage(image, for: .normal)
            button.accessibilityLabel = label
        } else {
            expansionButton.image = image
            expansionButton.accessibilityLabel = label
        }
    }

    func closeConversationImmediately() {
        selection.pendingID = nil
        clearConversationSelection()
        clearDetailContent()
    }

    /// Leave the outgoing detail visible until the sidebar finishes sliding.
    func clearConversationSelection() {
        titleAligner.stop()
        list.setSelectedConversation(nil)
        selection.isSelected = false
        endBubbleResize()
        updateScrollIndicator()
        expansionHost.setRightBarButton(nil, animated: false)
        setDetailExpanded(false)
        updateColumnGeometry()
    }

    func restoreConversation(
        _ id: Conversation.ID?,
        scrollPosition: ChatMessagesViewController.ScrollPosition? = nil
    ) {
        loadViewIfNeeded()
        sidebarTransition = nil
        messagesMinimumWidth.isActive = false
        closeConversationImmediately()
        if let id, let conversation = messageSession.conversation(withID: id) {
            list.setSelectedConversation(id)
            setDetailTitle(conversation.title)
            showConversation(id)
            messages.restoreScrollPositionOnNextLayout(scrollPosition)
            expansionHost.setRightBarButton(expansionItem, animated: false)
        }
    }

    func refreshRestoredDetailToolbar() {
        DispatchQueue.main.async { [weak self] in
            guard let self, isConversationOnTop else { return }
            expansionHost.setRightBarButton(nil, animated: false)
            showExpansionButton()
        }
    }

    func clearDetailContent() {
        detailNavigation.popToRootViewController(animated: false)
        selection.detailID = nil
        setDetailTitle(nil)
        messages.showConversation(nil)
        // Keep the divider opaque with the moving list edge until dismissal finishes,
        // including when the sidebar reverses to open another conversation.
        separator.isHidden = !showsDetailColumn
        updateColumnGeometry()
    }

    private func pushMeetingPlace() {
        guard isConversationOnTop, detailNavigation.transitionCoordinator == nil else { return }

        let destination = MeetingPlaceViewController()
        expansionHost.setRightBarButton(nil, animated: false)
        detailNavigation.pushViewController(destination, animated: true)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        guard navigationController === detailNavigation else { return }
        updateDetailBarContainer(for: viewController)
    }

    private func updateDetailBarContainer(for viewController: UIViewController) {
        // Only the detail's title bar changes ownership on push and pop. The outer
        // controller must keep forwarding size controls to the vertical toolbar.
        let behavior: UIBarContainerBehavior = viewController === detail ? .local : .automatic
        if detailNavigation.barContainerBehavior != behavior {
            detailNavigation.barContainerBehavior = behavior
            detailNavigation.setNeedsUpdateOfVerticalBarConfiguration()
        }
    }

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        guard navigationController === detailNavigation else { return }
        // Reapply the actual destination after an interactive transition is cancelled.
        updateDetailBarContainer(for: viewController)
        guard viewController === detail, selection.isSelected else { return }
        showExpansionButton()
    }

    /// Yields to `messagesMinimumWidth` during sidebar transitions.
    private func messagesLeading(to content: UILayoutGuide) -> NSLayoutConstraint {
        let leading = messages.view.leadingAnchor.constraint(equalTo: content.leadingAnchor)
        leading.priority = .required - 1
        return leading
    }

    private func configureDetail() {
        detail.onTitleTap = { [weak self] name in
            // Let a contact slide finish before reversing it.
            guard let self, detailSizeTransition == nil else { return }
            // Tapping the title again closes the contact, as in Messages.
            if showsContact {
                hideContact()
            } else {
                showContact(named: name)
            }
        }
        messages.onMeetingPlaceTap = { [weak self] in self?.pushMeetingPlace() }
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
            messages.composer,
            in: detail.view,
            below: messages.view,
            tracksKeyboardFocus: true
        )
        messages.alignComposerTrailing(composerTrailing)
        messages.didMove(toParent: detail)
        updateExpansionButton()
    }
}

#Preview("Conversation in Split View", traits: .landscapeLeft) {
    let chat = ChatSplitViewController(messageSession: ChatMessageSession())
    let navigation = UINavigationController(rootViewController: chat)
    chat.restoreConversation(chat.messageSession.conversations[4].id)
    return navigation
}
