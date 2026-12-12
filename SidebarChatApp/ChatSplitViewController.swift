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
    private static let listFractionKey = "ChatListWidthFraction"
    /// The list's share of the window beside a conversation. UIKit also remembers a dragged column
    /// width across launches, so keep this in step with it.
    private var listFraction: CGFloat = {
        let stored = UserDefaults.standard.double(forKey: ChatSplitViewController.listFractionKey)
        return stored > 0 ? stored : ChatColumnLayout.defaultListFraction
    }()
    private var isFollowingDivider = false
    private var draggedWidth: CGFloat?
    private static let interruptedDragKey = "ChatInterruptedDividerDrag"
    private var keepsDividerWidth = UserDefaults.standard.bool(forKey: ChatSplitViewController.interruptedDragKey)
    private var dividerDrag: (location: CGFloat, width: CGFloat, usesNativeDivider: Bool)?
    private var dividerReturn: UIViewPropertyAnimator?
    /// Whether the window is changing size, when UIKit can briefly clamp the list column.
    private var isTransitioningSize = false
    /// The divider resizing last applied to the split.
    private var appliedListResize = false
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
            return .init(navigationBar: detailNavigation.navigationBar, listColumn: listColumn.view, list: list.view, pane: messages.view, window: window)
        },
        onSettle: { [weak self] in self?.updateScrollIndicator() }
    )
    var detailIsExpanded = false
    lazy var messagesMinimumWidth = messages.view.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
    var detailSizeTransition: UUID?
    private lazy var splitLeading = split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor)
    private lazy var splitTrailing = split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
    private lazy var listTrailing = list.view.trailingAnchor.constraint(equalTo: listColumn.view.trailingAnchor)
    private var selectTrailing: NSLayoutConstraint?
    private let selectTrailingMargin: CGFloat = 20
    /// UIKit moves the tiled sidebar with a critically damped spring of stiffness 341,
    /// which is a 0.34 s perceptual duration.
    private let sidebarSpringDuration: TimeInterval = 0.34
    var hingePosition: CGFloat?
    private lazy var detailSizeButton = UIBarButtonItem(
        image: nil,
        primaryAction: UIAction { [weak self] _ in self?.toggleDetailSize() }
    )
    private var selectionSummary: ConversationSelectionViewController?
    private var selectionSummaryTransition: UUID?
    private var searchCenterOffset: CGFloat = 0
    private var selectionToolbarTransition: SelectionToolbarTransition?
    var hasSelectionSummary: Bool { selectionSummary != nil }
    private var showsDetailColumn: Bool {
        selection.isSelected || hasSelectionSummary
    }
    var showsContact = false {
        didSet { (detail.navigationItem.titleView as? ConversationTitleButton)?.showsContact = showsContact }
    }
    /// Whether the conversation was expanded when the contact opened, to restore it on close.
    var contactEndedExpansion = false
    /// How far the split extends past the trailing edge while the contact inspector slides in or out
    /// beside an expanded conversation.
    var contactInspectorOffset: CGFloat = 0
    /// The detail size control, hidden while the contact inspector narrows the conversation.
    private var detailSizeItem: UIBarButtonItem? { showsContact || hasSelectionSummary ? nil : detailSizeButton }
    var sidebarTransition: UUID?
    private var allowsSidebarButtonOverride = false
    private var nativeSidebarAction: (item: UIBarButtonItem, action: UIAction?)?
    private lazy var openTiledSidebarAction = UIAction { [weak self] _ in
        self?.openTiledSidebar()
    }
    private lazy var transitionControl = ConversationTransitionControl(chat: self)

    let messageSession: ChatMessageSession

    init(messageSession: ChatMessageSession) {
        self.messageSession = messageSession
        messages = ChatMessagesViewController(presentation: .split, messageSession: messageSession)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var search: ConversationSearch { list.search }

    func setSearch(_ search: ConversationSearch) {
        list.setSearch(search)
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
        primary.barContainerBehavior = .local
        split.setViewController(primary, for: .primary)

        configureDetail()
        split.setViewController(detailNavigation, for: .secondary)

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
        list.installSelectionControls(in: listColumn)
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
        // The grip straddles both panes, which clip their content, so each pane draws its half.
        dividerHandle.install(list: listColumn.view, detail: detailNavigation.view)
        // The divider appears and leaves in many places; the grip follows each change in the same
        // layout, including while the contact slides the list back in.
        separator.onVisibilityChange = { [weak self] in self?.updateDividerHandle() }
        let drag = UILongPressGestureRecognizer(target: self, action: #selector(dragDivider(_:)))
        drag.delegate = self
        drag.minimumPressDuration = 0
        split.view.addGestureRecognizer(drag)
        let edgePan = UIPanGestureRecognizer(target: self, action: #selector(dragDivider(_:)))
        edgePan.maximumNumberOfTouches = 1
        edgePan.delegate = self
        split.view.addGestureRecognizer(edgePan)
        listColumn.onLayout = { [weak self] in
            self?.followDraggedDivider()
            self?.updateDividerHandle()
        }
    }

    private func observeList() {
        list.onScrollBeginDragging = { [weak self] in
            guard let self, selection.isSelected, !isMovingPanes else { return }
            list.collectionView.showsVerticalScrollIndicator = true
        }
        list.onScroll = { [weak self] in
            guard let self, !selection.isSelected else { return }
            updateScrollIndicator(show: true)
        }
        messages.onScroll = { [weak self] in
            guard let self, selection.isSelected, detailNavigation.topViewController === detail else { return }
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
            guard let self, let selected = selection.selectedID, ids.contains(selected) else { return }
            dismissConversation()
        }
        list.onSelectionModeChange = { [weak self] count, updateList in
            self?.updateSelectionSummary(count, updateList: updateList)
        }
        list.onMultipleSelectionChange = { [weak self] count in
            self?.selectionSummary?.showCount(count)
        }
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
        guard let primary = listColumn.navigationController else { return }
        let behavior: UIBarContainerBehavior = searchIsActive && showsDetailColumn ? .automatic : .local
        guard primary.barContainerBehavior != behavior else { return }
        primary.barContainerBehavior = behavior
    }

    private func updateSelectionSummary(_ count: Int?, updateList: @escaping (Bool) -> Void) {
        if let count {
            titleAligner.stop()
            if showsContact { hideContact() }
            detailNavigation.popToRootViewController(animated: false)
            let secondary = split.viewController(for: .secondary)
            let installed = (secondary as? UINavigationController)?.topViewController ?? secondary
            let summary = installed as? ConversationSelectionViewController ?? ConversationSelectionViewController()
            summary.showCount(count)
            if installed !== summary {
                // Size the live summary in the offscreen column before bringing it into view.
                split.setViewController(summary, for: .secondary)
                if !selection.isSelected { view.layoutIfNeeded() }
            }
            setSelectionSummary(summary, updateList: updateList)
        } else {
            setSelectionSummary(nil, updateList: updateList)
        }
    }

    private func setSelectionSummary(
        _ summary: ConversationSelectionViewController?, updateList: @escaping (Bool) -> Void
    ) {
        let animateList = view.window != nil && !UIAccessibility.isReduceMotionEnabled
        let animate = !selection.isSelected && animateList
        let update = {
            self.selectionSummary = summary
            self.dividerHandle.attachDetailHalf(to: summary?.view ?? self.detailNavigation.view)
            if summary != nil {
                self.navigationItem.setRightBarButton(nil, animated: false)
                self.splitSidebar?.isHidden = true
                self.separator.isHidden = false
            } else {
                if !animate { self.split.setViewController(self.detailNavigation, for: .secondary) }
                self.navigationItem.setRightBarButton(self.selection.isSelected ? self.detailSizeItem : nil, animated: false)
            }
            if !animate { self.separator.isHidden = !self.showsDetailColumn }
            self.updateColumnGeometry()
        }
        guard animate else {
            selectionSummaryTransition = nil
            finishSelectionToolbarTransition()
            if animateList {
                animatePaneResize({ updateList(true) }) { _ in }
            } else {
                updateList(true)
            }
            update()
            return
        }
        let startingFromList = summary != nil && selectionSummaryTransition == nil
        let transition = UUID()
        selectionSummaryTransition = transition
        if startingFromList {
            // Staging the wider column moves UIKit’s glass. Measure it first, relative
            // to the list so closing the sidebar does not change the destination.
            searchCenterOffset = view.window.flatMap { floatingSearchControl(in: $0) }.map {
                $0.convert($0.bounds, to: list.view).midX - list.view.bounds.midX
            } ?? 0
            // Stage the line at the window edge, behind the vertical toolbar. The list's
            // content and its controls still end at the same safe-area edge.
            updateColumnGeometry()
            view.layoutIfNeeded()
            separator.isHidden = false
        }
        prepareSelectionToolbarTransition()
        // Entry uses the visible position. Done restores a new native toolbar
        // without the previous sidebar alignment transform.
        if startingFromList { searchCenterOffset -= searchBarAligner.appliedOffset }
        let hidesSidebar = summary != nil && splitSidebar?.isHidden == false
        animatePaneResize(withSidebar: hidesSidebar) {
            update()
            updateList(self.selectionToolbarTransition == nil)
            self.view.layoutIfNeeded()
            self.selectionToolbarTransition?.layout(
                in: self.list.view, showingTrash: summary != nil, query: self.search.text,
                searchOffset: self.sidebarTransition == nil ? self.searchCenterOffset : 0,
                trashEnabled: (summary?.count ?? 0) > 0
            )
        } completion: { [weak self] _ in
            guard let self, selectionSummaryTransition == transition else { return }
            selectionSummaryTransition = nil
            // Leave the summary mounted while it moves away. Replacing it earlier makes UIKit
            // rebuild the split while the list is changing width.
            if !hasSelectionSummary { split.setViewController(detailNavigation, for: .secondary) }
            separator.isHidden = !showsDetailColumn
            updateColumnGeometry()
            view.layoutIfNeeded()
            finishSelectionToolbarTransition()
            updateScrollIndicator()
        }
    }

    func prepareSelectionToolbarTransition() {
        guard selectionToolbarTransition == nil, let navigation = listColumn.navigationController else { return }
        let transition = SelectionToolbarTransition(toolbar: navigation.toolbar, container: navigation.view)
        transition.layout(
            in: list.view, showingTrash: hasSelectionSummary, query: search.text,
            searchOffset: searchCenterOffset, trashEnabled: (selectionSummary?.count ?? 0) > 0
        )
        selectionToolbarTransition = transition
        list.suspendSelectionToolbar()
    }

    private func finishSelectionToolbarTransition() {
        guard let toolbarTransition = selectionToolbarTransition else { return }
        list.updateSelectionToolbar(animated: false)
        listColumn.navigationController?.view.layoutIfNeeded()
        toolbarTransition.finish()
        selectionToolbarTransition = nil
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
        finishSelectionToolbarTransition()
        titleAligner.stop()
        searchBarAligner.stop()
        transitionControl.removeFromSuperview()
        edgeScrollIndicator.detach()
    }

    private var isMovingPanes: Bool {
        sidebarTransition != nil || titleAligner.blocksDividerDrag || detailSizeTransition != nil || selectionSummaryTransition != nil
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

    func updateNavigationTitles() {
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

    var columnLayout: ChatColumnLayout {
        ChatColumnLayout(
            fullWidth: view.window?.bounds.width ?? view.bounds.width,
            hingePosition: hingePosition,
            toolbarInset: view.safeAreaInsets.right,
            boundsWidth: view.bounds.width,
            showsDetailColumn: showsDetailColumn,
            offscreenDividerWidth: selectionSummaryTransition != nil ? separator.bounds.width
                : (selection.detailID != nil ? 0 : nil),
            // The summary has no fixed message layout. Keeping its old secondary minimum
            // can briefly collapse the primary column as UIKit replaces the conversation.
            hasSelectionSummary: hasSelectionSummary,
            contactInspectorOffset: contactInspectorOffset,
            listFraction: listFraction,
            allowsListResize: allowsListResize,
            draggedWidth: allowsListResize ? draggedWidth : nil,
            keepsDividerWidth: showsDetailColumn && hingePosition == nil && (keepsDividerWidth || hasSelectionSummary)
        )
    }

    /// Both a conversation and the selection count support resizing once the split settles.
    private var allowsListResize: Bool {
        showsDetailColumn && !detailIsExpanded && hingePosition == nil
            && !showsContact && contactInspectorOffset == 0 && !isMovingPanes && !isTransitioningSize
            && view.window != nil
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        isTransitioningSize = true
        updateListResizing()
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.isTransitioningSize = false
            self?.updateListResizing()
        }
    }

    /// Applies the column limits when the divider starts or stops accepting drags.
    func updateListResizing() {
        if appliedListResize != allowsListResize {
            updateColumnGeometry()
        } else {
            updateDividerHandle()
        }
    }

    /// Adopts the list width UIKit sets while the person drags the divider, so the detail and its
    /// bubbles take the remaining width. Also adopts a width UIKit restored from an earlier launch.
    private func followDraggedDivider() {
        guard !isFollowingDivider, appliedListResize, allowsListResize, draggedWidth == nil else { return }
        let layout = columnLayout
        guard !layout.keepsDividerWidth else { return }
        let width = split.primaryColumnWidth
        guard abs(width - layout.listWidth) >= 0.5,
              width >= ChatColumnLayout.minimumListWidth - 0.5, width <= layout.maximumListWidth + 0.5,
              layout.fullWidth > 0 else { return }
        rememberListWidth(width, fullWidth: layout.fullWidth)
        isFollowingDivider = true
        updateColumnGeometry()
        isFollowingDivider = false
    }

    private func rememberListWidth(_ width: CGFloat, fullWidth: CGFloat) {
        guard listFraction != width / fullWidth else { return }
        listFraction = width / fullWidth
        UserDefaults.standard.set(Double(listFraction), forKey: Self.listFractionKey)
    }

    /// The grip stays with the visible divider beside a conversation in split view, including
    /// while the panes slide to open or close the conversation or its contact, so it never vanishes
    /// from a moving divider. Beside the contact, the list and divider leave the screen. The tiled
    /// sidebar also changes this view's size; only a size change without moving panes, such as a
    /// rotation, removes the grip.
    private var showsDividerHandle: Bool {
        !separator.isHidden && separator.window != nil && !detailIsExpanded
            && hingePosition == nil && detailSizeTransition == nil && selectionSummaryTransition == nil
            && (isMovingPanes || !isTransitioningSize)
    }

    private func updateDividerHandle() {
        let shown = showsDividerHandle
        if shown { dividerHandle.bringToFront() }
        dividerHandle.setShown(shown, animated: !isMovingPanes && !dividerHandle.isShown)
    }

    private func updateHingePosition() {
        let position = view.reservedRegions(kind: .division)
            .map(\.frame)
            .first { $0.height > $0.width && $0.midX > view.bounds.minX && $0.midX < view.bounds.maxX }?
            .midX
        guard hingePosition != position else { return }
        hingePosition = position
        guard selection.isSelected else { return }
        detailSizeTransition = nil
        messages.finishBubbleResize()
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

    /// Applies `columnLayout` to the split. Keep this order: each split width setter lays out the
    /// columns synchronously.
    func updateColumnGeometry() {
        if !allowsListResize {
            draggedWidth = nil
            dividerDrag = nil
            stopDividerReturn()
        }
        list.separatorsExtendToTrailingEdge = !showsDetailColumn
        updateMessagesTrailingInset()
        let layout = columnLayout
        if detailSizeTransition == nil && !hasSelectionSummary {
            messages.updatePaneWidth(detailIsExpanded ? layout.expandedDetailWidth : layout.splitDetailWidth)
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
        appliedListResize = layout.allowsListResize
        titleAligner.layoutDividerTitle(at: layout.listWidth)
        updateDividerHandle()
    }

    private func selectConversation(_ id: Conversation.ID) {
        guard let conversation = messageSession.conversation(withID: id) else { return }
        prepareConversation(conversation)
        if let sidebar = splitSidebar, sidebarTransition != nil || !sidebar.isHidden {
            selection.pendingID = id
            if !sidebar.isHidden { sidebar.isHidden = true }
        } else if selection.isSelected {
            showConversation(id)
        } else {
            animateOpening(conversation)
        }
    }

    private func prepareConversation(_ conversation: Conversation) {
        let id = conversation.id
        if !hasSelectionSummary, selectionSummaryTransition != nil {
            selectionSummaryTransition = nil
            finishSelectionToolbarTransition()
            split.setViewController(detailNavigation, for: .secondary)
        }
        if let sidebar = tabBarController?.sidebar,
           sidebarTransition != nil, !sidebar.isHidden, sidebar.preferredLayout == .tile {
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
            detailNavigation.popToRootViewController(animated: selection.isSelected && sidebarTransition == nil)
        }
        // The expansion control belongs to the stationary vertical toolbar.
        if detailNavigation.transitionCoordinator == nil {
            AppInstrumentation.shared.measure("open.toolbar") { navigationItem.setRightBarButton(detailSizeItem, animated: false) }
        }
        if !selection.isSelected {
            // Lay out the native title while the already-sized detail column is still offscreen.
            searchBarAligner.tick()
            AppInstrumentation.shared.measure("selection.titleLayout") { detailNavigation.layoutTitle() }
            AppInstrumentation.shared.measure("selection.messageLayout") { messages.prepareForPresentation() }
            startTitleAlignment(followingPane: sidebarTransition != nil || splitSidebar?.isHidden != false, handoff: .conversation)
        }
    }

    private func animateOpening(_ conversation: Conversation) {
        let id = conversation.id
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
            AppInstrumentation.shared.measure("open.titleLayout") { self.detailNavigation.layoutTitle() }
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

    func startTitleAlignment(
        outgoing: Bool = false, followingPane: Bool = false, handoff: DetailTitleAligner.Handoff = .contact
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
            AppInstrumentation.shared.measure("open.sidebarMode") { tabBarController?.sidebar.preferredLayout = .overlap }
        }
        updateScrollIndicator()
        separator.isHidden = false
        AppInstrumentation.shared.measure("open.geometry") { updateColumnGeometry() }
    }

    func toggleDetailSize() {
        guard selection.isSelected else { return }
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
            self.messages.resizeBubbles(toPaneWidth: expanded ? self.columnLayout.expandedDetailWidth : self.columnLayout.splitDetailWidth)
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
        updateDetailSizeButton()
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

    /// Settles the columns, titles and scroll indicator once the current resize ends.
    func finishDetailResize() {
        detailSizeTransition = nil
        messages.finishBubbleResize()
        updateColumnGeometry()
        updateNavigationTitles()
        updateScrollIndicator()
    }

    /// The curve shared by the detail size and contact inspector slides.
    func animatePaneResize(
        withSidebar: Bool = false, _ animations: @escaping () -> Void, completion: @escaping (Bool) -> Void
    ) {
        let options: UIView.AnimationOptions = [.beginFromCurrentState, .allowUserInteraction]
        if withSidebar {
            UIView.animate(springDuration: sidebarSpringDuration, bounce: 0, options: options,
                           animations: animations, completion: completion)
            return
        }
        UIView.animate(
            withDuration: 0.3, delay: 0, options: options.union(.curveEaseInOut),
            animations: animations, completion: completion
        )
    }

    /// Shows the detail size control in the vertical toolbar.
    func showDetailSizeControl() {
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

    func dismissConversation() {
        selection.pendingID = nil
        clearConversation()
        hideDetail()
    }

    func clearConversation() {
        titleAligner.stop()
        list.clearSelection()
        selection.isSelected = false
        detailSizeTransition = nil
        messages.finishBubbleResize()
        updateScrollIndicator()
        navigationItem.setRightBarButton(nil, animated: false)
        setDetailExpanded(false)
        updateColumnGeometry()
    }

    var messageScrollPosition: ChatMessagesViewController.ScrollPosition? { messages.scrollPosition() }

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
            guard let self, selection.isSelected, detailNavigation.topViewController === detail else { return }
            navigationItem.setRightBarButton(nil, animated: false)
            showDetailSizeControl()
        }
    }

    func hideDetail() {
        detailNavigation.popToRootViewController(animated: false)
        selection.detailID = nil
        setDetailTitle(nil)
        messages.showConversation(nil)
        // Keep the divider opaque with the moving list edge until dismissal finishes,
        // including when the sidebar reverses to open another conversation.
        separator.isHidden = !showsDetailColumn
        updateColumnGeometry()
    }

    private func openMeetingPlace() {
        guard selection.isSelected,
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
        guard viewController === detail, selection.isSelected else { return }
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

extension ChatSplitViewController: UIGestureRecognizerDelegate {
    private var visibleDividerWidth: CGFloat {
        listColumn.view.layer.presentation()?.bounds.width ?? split.primaryColumnWidth
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard allowsListResize, let target = touch.view,
              abs(touch.location(in: split.view).x - visibleDividerWidth) <= 22 else { return false }
        let startsInPane = target.isDescendant(of: listColumn.view)
            || target.isDescendant(of: selectionSummary?.view ?? detail.view)
        return (gestureRecognizer is UIPanGestureRecognizer) == (startsInPane && dividerReturn == nil)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: split.view)
        return abs(velocity.x) > abs(velocity.y)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer is UIPanGestureRecognizer && other is UIPanGestureRecognizer
            && other.view?.isDescendant(of: split.view) == true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        !(gestureRecognizer is UIPanGestureRecognizer) && !(other.view is UIScrollView)
    }

    @objc private func dragDivider(_ drag: UIGestureRecognizer) {
        guard allowsListResize else { return }
        let layout = columnLayout
        let location = drag.location(in: split.view).x
        switch drag.state {
        case .began:
            let interrupted = dividerReturn != nil
            let width = interrupted ? visibleDividerWidth : split.primaryColumnWidth
            let pan = drag as? UIPanGestureRecognizer
            let start = location - (pan?.translation(in: split.view).x ?? 0)
            dividerDrag = (start, width, !interrupted && pan == nil)
            if let dividerReturn {
                dividerReturn.pauseAnimation()
                return
            }
            guard pan != nil else { return }
            draggedWidth = width
            fallthrough
        case .changed:
            if dividerReturn != nil {
                let width = visibleDividerWidth
                stopDividerReturn()
                dividerDrag?.width = width
                draggedWidth = width
            }
            guard let dividerDrag else { return }
            let width = dividerDrag.width + location - dividerDrag.location
            let limited = layout.limitedListWidth(width)
            guard width != limited || draggedWidth != nil || layout.keepsDividerWidth else { return }
            draggedWidth = layout.resistedListWidth(width, startingAt: dividerDrag.width)
            rememberListWidth(limited, fullWidth: layout.fullWidth)
            updateColumnGeometry()
        case .ended, .cancelled:
            dividerReturn?.startAnimation()
            finishDividerDrag()
            dividerDrag = nil
        default: break
        }
    }

    private func finishDividerDrag() {
        guard let draggedWidth else { return }
        self.draggedWidth = nil
        let beyondLimit = abs(draggedWidth - columnLayout.listWidth) >= 0.5
        let pinWidth = hasSelectionSummary || dividerDrag?.usesNativeDivider == false || !beyondLimit
        if keepsDividerWidth != pinWidth {
            keepsDividerWidth = pinWidth
            UserDefaults.standard.set(pinWidth, forKey: Self.interruptedDragKey)
        }
        guard beyondLimit,
              !UIAccessibility.isReduceMotionEnabled, UIView.areAnimationsEnabled else {
            updateColumnGeometry()
            return
        }
        if !hasSelectionSummary, detailNavigation.topViewController === detail {
            startTitleAlignment(followingPane: true, handoff: .divider)
        }
        let resizingMessages = hasSelectionSummary ? nil : messages
        resizingMessages?.beginBubbleResize()
        let animator = UIViewPropertyAnimator(
            duration: 0.25,
            controlPoint1: CGPoint(x: 1.0 / 3.0, y: 1),
            controlPoint2: CGPoint(x: 2.0 / 3.0, y: 1)
        )
        dividerReturn = animator
        animator.addAnimations { [weak self] in
            guard let self else { return }
            resizingMessages?.resizeBubbles(toPaneWidth: columnLayout.splitDetailWidth)
            updateColumnGeometry()
            view.layoutIfNeeded()
        }
        animator.addCompletion { [weak self] _ in
            self?.dividerReturn = nil
            resizingMessages?.finishBubbleResize()
        }
        animator.startAnimation()
    }

    private func stopDividerReturn() {
        guard let dividerReturn else { return }
        dividerReturn.stopAnimation(true)
        self.dividerReturn = nil
        messages.finishBubbleResize()
    }
}

#Preview("Conversation in Split View", traits: .landscapeLeft) {
    let chat = ChatSplitViewController(messageSession: ChatMessageSession())
    let navigation = UINavigationController(rootViewController: chat)
    chat.restoreConversation(chat.messageSession.conversations[4].id)
    return navigation
}
