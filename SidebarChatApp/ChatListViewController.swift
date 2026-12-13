import AnimationTesting
import UIKit

final class ChatListViewController: UICollectionViewController,
    UISearchBarDelegate,
    UISearchControllerDelegate
{
    var separatorsExtendToTrailingEdge = false {
        didSet {
            guard isViewLoaded, oldValue != separatorsExtendToTrailingEdge else { return }
            for case let cell as ConversationTitleCell in collectionView.visibleCells {
                cell.setSeparatorExtendsToTrailingEdge(separatorsExtendToTrailingEdge)
            }
        }
    }

    private let messageSession: ChatMessageSession
    private(set) var selectedConversationID: Conversation.ID?
    private var isInSelectionMode = false
    private var checkedConversationIDs: Set<Conversation.ID> {
        Set(
            (collectionView.indexPathsForSelectedItems ?? []).compactMap {
                dataSource.itemIdentifier(for: $0)
            }
        )
    }
    private weak var selectionHost: UIViewController?
    private(set) lazy var selectBar: UINavigationBar = {
        let bar = UINavigationBar()
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance

        let item = UINavigationItem()
        item.style = .editor
        item.setRightBarButton(selectItem, animated: false)
        bar.setItems([item], animated: false)
        bar.translatesAutoresizingMaskIntoConstraints = false
        return bar
    }()
    private lazy var selectBarSpace: UIBarButtonItem = {
        let spacer = UIView()
        spacer.isUserInteractionEnabled = false
        spacer.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            spacer.widthAnchor.constraint(equalToConstant: 73),
            spacer.heightAnchor.constraint(equalToConstant: 40)
        ])
        let item = UIBarButtonItem(customView: spacer)
        item.hidesSharedBackground = true
        return item
    }()
    private lazy var selectItem = {
        let item = UIBarButtonItem(
            title: "Select",
            primaryAction: UIAction { [weak self] _ in
                self?.setSelectionModeEnabled(true)
            }
        )
        item.identifier = "chat.selectionAction"
        return item
    }()
    private lazy var doneItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            systemItem: .done,
            primaryAction: UIAction { [weak self] _ in
                self?.setSelectionModeEnabled(false)
            }
        )
        item.isSpringLoaded = true
        item.identifier = "chat.selectionAction"
        return item
    }()
    private lazy var trashItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            systemItem: .trash,
            primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                confirmDeletion(of: checkedConversationIDs, from: trashItem)
            }
        )
        item.accessibilityLabel = "Delete Selected Conversations"
        return item
    }()
    var onDeleteConversations: ((Set<Conversation.ID>) -> Void)?
    var selectedRow: IndexPath? {
        selectedConversationID.flatMap { dataSource.indexPath(for: $0) }
    }

    private var selectionAwaitsSearchDismissal = false

    private lazy var searchControls = ConversationSearchControls(
        presentation: presentation,
        delegate: self
    ) {
        [weak self] scope in
        self?.search.scope = scope
    }

    private var matchingMessagePreviews: [Conversation.ID: String] = [:]
    var search = ConversationSearch() {
        didSet {
            guard search != oldValue else { return }
            searchControls.update(search)
            guard reloadConversations() else { return }
            let top = CGPoint(x: 0, y: -collectionView.adjustedContentInset.top)
            collectionView.setContentOffset(top, animated: false)
        }
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        guard !selectionAwaitsSearchDismissal, !isInSelectionMode else { return }
        search.text = searchText
    }

    /// Reports whether the search field is focused, so the split can let UIKit present it.
    var onSearchPresentationChange: ((Bool) -> Void)?

    func willPresentSearchController(_ searchController: UISearchController) {
        onSearchPresentationChange?(true)
        searchControls.setScopeVisible(true, on: selectionHost?.navigationItem)
    }

    func willDismissSearchController(_ searchController: UISearchController) {
        searchControls.setScopeVisible(false, on: selectionHost?.navigationItem)
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        onSearchPresentationChange?(false)
        if selectionAwaitsSearchDismissal {
            selectionAwaitsSearchDismissal = false
            searchController.searchBar.text = search.text
            onConversationSelectionChange?(selectedConversationID)
        } else {
            search.text = searchController.searchBar.text ?? ""
        }
    }

    @discardableResult
    private func reloadConversations() -> Bool {
        let (ids, previews) = search.results(in: messageSession)
        if ids.isEmpty, !search.query.isEmpty {
            var empty = UIContentUnavailableConfiguration.search()
            empty.text = "No Results"
            empty.secondaryText = "Check the spelling or try a new search."
            contentUnavailableConfiguration = empty
        } else {
            contentUnavailableConfiguration = nil
        }
        let current = dataSource.snapshot()
        let idsChanged = current.itemIdentifiers != ids
        let changedPreviews = ids.filter {
            matchingMessagePreviews[$0] != previews[$0] && current.indexOfItem($0) != nil
        }
        matchingMessagePreviews = previews
        guard idsChanged || !changedPreviews.isEmpty else { return false }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Conversation.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(ids)
        snapshot.reconfigureItems(changedPreviews)
        dataSource.apply(snapshot, animatingDifferences: false)
        return idsChanged
    }

    var usesSelectionToolbar: Bool {
        presentation == .split && traitCollection.userInterfaceIdiom != .pad
    }

    func installSelectionControls(in host: UIViewController) {
        selectionHost = host
        host.definesPresentationContext = true
        host.navigationItem.preferredSearchBarPlacement = usesSelectionToolbar ? .integrated : .stacked
        host.navigationItem.hidesSearchBarWhenScrolling = presentation == .stack
        updateNavigationItems(animated: false)
    }

    private func updateNavigationItems(animated: Bool, updatesToolbar: Bool = true) {
        guard let host = selectionHost else { return }
        let item = host.navigationItem
        if updatesToolbar { updateSelectionToolbar(animated: animated) }
        if usesSelectionToolbar {
            item.setRightBarButtonItems([selectBarSpace], animated: false)
            selectBar.topItem?.setRightBarButton(
                isInSelectionMode ? doneItem : selectItem,
                animated: animated
            )
        } else {
            item.setRightBarButtonItems(
                isInSelectionMode ? [trashItem, doneItem] : [selectItem],
                animated: animated
            )
        }
    }

    func suspendSelectionToolbar() {
        guard let host = selectionHost else { return }
        host.setToolbarItems([], animated: false)
        searchControls.remove(from: host.navigationItem)
    }

    func updateSelectionToolbar(animated: Bool) {
        guard let host = selectionHost else { return }
        let item = host.navigationItem
        let toolbarTransitionIdentifier = "chat.bottomControl"
        item.searchBarPlacementBarButtonItem.identifier = toolbarTransitionIdentifier
        trashItem.identifier = toolbarTransitionIdentifier
        if !isInSelectionMode {
            item.searchBarPlacementAllowsToolbarIntegration = usesSelectionToolbar
            item.searchController = searchControls.controller
            searchControls.controller.searchBar.text = search.text
        }
        let toolbarItems: [UIBarButtonItem]
        if usesSelectionToolbar {
            toolbarItems = isInSelectionMode
                ? [.flexibleSpace(), trashItem]
                : [item.searchBarPlacementBarButtonItem]
        } else {
            toolbarItems = []
        }
        // Keep the outgoing search view attached until UIKit matches the toolbar items.
        host.setToolbarItems(toolbarItems, animated: animated)
        if isInSelectionMode { searchControls.remove(from: item) }
        host.navigationController?.setToolbarHidden(toolbarItems.isEmpty, animated: animated)
    }

    func setSelectionModeEnabled(_ selecting: Bool) {
        guard isInSelectionMode != selecting else { return }
        isInSelectionMode = selecting
        if !selecting {
            for row in collectionView.indexPathsForSelectedItems ?? [] {
                collectionView.deselectItem(at: row, animated: false)
            }
        }
        if selecting { searchControls.controller.isActive = false }
        updateTrashItem()
        collectionView.layoutIfNeeded()
        let update = { (updatesToolbar: Bool) in
            self.updateNavigationItems(
                animated: !UIAccessibility.isReduceMotionEnabled,
                updatesToolbar: updatesToolbar
            )
            self.collectionView.isEditing = selecting
            self.refreshVisibleRows(self.collectionView.indexPathsForVisibleItems)
            // Recalculate the native separator insets during the row animation.
            self.collectionView.collectionViewLayout.invalidateLayout()
            self.collectionView.layoutIfNeeded()
        }
        if let onSelectionModeChange {
            onSelectionModeChange(selecting ? checkedConversationIDs.count : nil, update)
        } else {
            UIView.animate(
                withDuration: 0.3,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                update(true)
            }
        }
        view.setNeedsLayout()
    }

    private func updateTrashItem() {
        setNeedsUpdateProperties()
        updatePropertiesIfNeeded()
    }

    override func updateProperties() {
        super.updateProperties()
        let count = checkedConversationIDs.count
        trashItem.isEnabled = count > 0
        trashItem.accessibilityValue = count == 1
            ? "1 conversation selected"
            : "\(count) conversations selected"
    }

    private func visibleCell(for id: Conversation.ID) -> ConversationTitleCell? {
        guard let row = dataSource.indexPath(for: id) else { return nil }
        return collectionView.cellForItem(at: row) as? ConversationTitleCell
    }

    private func confirmDeletion(of id: Conversation.ID) {
        guard let cell = visibleCell(for: id) else { return }
        confirmDeletion(of: [id], from: cell)
    }

    private func confirmDeletion(
        of ids: Set<Conversation.ID>,
        from source: any UIPopoverPresentationControllerSourceItem
    ) {
        guard !ids.isEmpty else { return }
        let title = ids.count == 1 ? "Delete Conversation?" : "Delete \(ids.count) Conversations?"
        let confirmation = UIAlertController(
            title: title,
            message: nil,
            preferredStyle: .actionSheet
        )
        confirmation.popoverPresentationController?.sourceItem = source
        confirmation.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        confirmation.addAction(UIAlertAction(
            title: "Delete",
            style: .destructive
        ) { [weak self] _ in
            guard let self else { return }
            if let selectedConversationID, ids.contains(selectedConversationID) {
                setSelectedConversation(nil)
            }
            messageSession.deleteConversations(ids)
            setSelectionModeEnabled(false)
            reloadConversations()
            onDeleteConversations?(ids)
        })
        present(confirmation, animated: true)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isInSelectionMode,
              let indexPath = indexPaths.first,
              let id = dataSource.itemIdentifier(for: indexPath) else { return nil }
        return UIContextMenuConfiguration(
            identifier: id as NSUUID,
            previewProvider: nil
        ) { [weak self] _ in
            UIMenu(children: [
                UIAction(
                    title: "Delete",
                    image: UIImage(systemName: "trash"),
                    attributes: .destructive
                ) { _ in
                    self?.confirmDeletion(of: id)
                }
            ])
        }
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfiguration configuration: UIContextMenuConfiguration,
        highlightPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        rowPreview(for: configuration)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfiguration configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        rowPreview(for: configuration)
    }

    private func rowPreview(for configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        // A deleted conversation has no row to return to.
        guard let id = configuration.identifier as? UUID,
              let cell = visibleCell(for: id) else { return nil }
        let parameters = UIPreviewParameters()
        // Lift the row in the shape of its selection background, over an opaque background.
        parameters.visiblePath = cell.selectionOutline
        parameters.backgroundColor = liftedConversationBackground
        return UITargetedPreview(view: cell, parameters: parameters)
    }

    var onConversationSelectionChange: ((Conversation.ID?) -> Void)?
    var onSelectionModeChange: ((Int?, @escaping (Bool) -> Void) -> Void)?
    var onSelectionCountChange: ((Int) -> Void)?
    var onListDragBegan: (() -> Void)?
    var onScroll: (() -> Void)?

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        (tabBarController as? ConversationTabBarController)?.beginTrackingListDrag(scrollView)
        onListDragBegan?()
    }

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        (tabBarController as? ConversationTabBarController)?.updateTabBarForListDrag(scrollView)
        onScroll?()
    }

    func handleRowTap(at row: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: row) else { return }
        if isInSelectionMode {
            if isChecked(at: row.item) {
                collectionView.deselectItem(at: row, animated: false)
            } else {
                collectionView.selectItem(at: row, animated: false, scrollPosition: [])
            }
            updateMultipleSelection(at: row)
            return
        }
        setSelectedConversation(selectedConversationID == id ? nil : id)
        if searchControls.controller.isActive {
            selectionAwaitsSearchDismissal = true
            searchControls.controller.isActive = false
        } else {
            onConversationSelectionChange?(selectedConversationID)
        }
    }

    /// Change the highlighted row without requesting navigation.
    func setSelectedConversation(_ id: Conversation.ID?) {
        guard id != selectedConversationID else { return }
        let previousRow = selectedRow
        selectedConversationID = id
        refreshVisibleRows([previousRow, selectedRow].compactMap { $0 })
    }

    private func refreshVisibleRows(_ rows: [IndexPath]) {
        for indexPath in rows {
            if let cell = collectionView.cellForItem(at: indexPath) as? ConversationTitleCell {
                updateSelection(of: cell, at: indexPath)
            }
        }
    }

    private lazy var cellRegistration = UICollectionView.CellRegistration<
        ConversationTitleCell,
        Conversation.ID
    > {
        [weak self] cell, _, id in
        guard let self else { return }
        let title = messageSession.conversation(withID: id)?.title ?? ""
        AppInstrumentation.shared.event("list.row.configure", input: ["conversation": title])
        cell.configure(
            name: title,
            preview: matchingMessagePreviews[id] ?? messageSession.latestMessage(for: id)
        )
    }

    private lazy var dataSource = UICollectionViewDiffableDataSource<Int, Conversation.ID>(
        collectionView: collectionView
    ) { [weak self] collectionView, indexPath, id in
        guard let self else { return nil }
        let cell = collectionView.dequeueConfiguredReusableCell(
            using: cellRegistration,
            for: indexPath,
            item: id
        )
        if presentation == .stack {
            cell.setFullWidthMargins(trailingInset: fullWidthTrailingInset)
        }
        cell.setSeparatorExtendsToTrailingEdge(separatorsExtendToTrailingEdge)
        updateSelection(of: cell, at: indexPath)
        return cell
    }

    private let presentation: ChatPresentation
    private static let fullWidthMargin: CGFloat = 20
    private var fullWidthTrailingInset = ChatListViewController.fullWidthMargin
    private var compactSelectionInsets: NSDirectionalEdgeInsets?

    init(presentation: ChatPresentation, messageSession: ChatMessageSession) {
        self.presentation = presentation
        self.messageSession = messageSession
        let configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        super.init(
            collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self,
                  !isInSelectionMode,
                  let id = dataSource.itemIdentifier(for: indexPath) else { return nil }
            let delete = UIContextualAction(
                style: .destructive,
                title: "Delete"
            ) { [weak self] _, _, completion in
                completion(false)
                self?.confirmDeletion(of: id)
            }
            delete.image = UIImage(systemName: "trash")
            let actions = UISwipeActionsConfiguration(actions: [delete])
            actions.performsFirstActionWithFullSwipe = false
            return actions
        }
        configuration.itemSeparatorHandler = { [weak self] indexPath, separator in
            var separator = separator
            if indexPath.item == 0 {
                separator.topSeparatorVisibility = .hidden
            }
            if let self, presentation == .stack {
                let trailing = fullWidthTrailingInset
                separator.topSeparatorInsets.trailing = trailing
                separator.bottomSeparatorInsets.trailing = trailing
            }
            return separator
        }
        collectionView.setCollectionViewLayout(
            UICollectionViewCompositionalLayout.list(using: configuration),
            animated: false
        )
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (controller: ChatListViewController, _) in
            controller.collectionView.collectionViewLayout.invalidateLayout()
        }
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.topEdgeEffect.style = .soft
        collectionView.keyboardDismissMode = .interactive
        collectionView.allowsMultipleSelectionDuringEditing = true
        collectionView.backgroundColor = conversationPaneBackground
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(messagesChanged(_:)),
            name: ChatMessageSession.didChangeMessages,
            object: messageSession
        )
        _ = cellRegistration
        reloadConversations()
    }

    @objc private func messagesChanged(_ notification: Notification) {
        if search.scope == .messages, !search.query.isEmpty {
            reloadConversations()
            return
        }
        guard let id = ChatMessageSession.changedConversationID(in: notification),
              let cell = visibleCell(for: id) else { return }
        cell.updatePreview(messageSession.latestMessage(for: id))
    }

    private var hasCollapsedSearch = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard presentation == .stack, !hasCollapsedSearch else { return }
        hasCollapsedSearch = true
        // UIKit leaves the bar open over a list that manages its own top inset.
        let top = -collectionView.contentInset.top
        if collectionView.contentOffset.y <= top {
            collectionView.setContentOffset(
                CGPoint(
                    x: collectionView.contentOffset.x,
                    y: top + searchControls.controller.searchBar.frame.height
                ),
                animated: false
            )
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        let topInset = view.safeAreaInsets.top
        if collectionView.contentInset.top != topInset {
            let offset = collectionView.contentOffset.y + collectionView.contentInset.top
            collectionView.contentInset.top = topInset
            collectionView.setContentOffset(
                CGPoint(x: collectionView.contentOffset.x, y: offset - topInset),
                animated: false
            )
            collectionView.verticalScrollIndicatorInsets.top = topInset
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        collectionView.reserveBottomSpace()
        if presentation == .stack {
            let safeArea = selectionHost?.view.safeAreaInsets ?? .zero
            // The collection already sits inside the pane's safe area. Avoid
            // adding the standard trailing margin a second time beside its bar.
            let trailing = max(0, Self.fullWidthMargin - safeArea.right)
            if trailing != fullWidthTrailingInset {
                fullWidthTrailingInset = trailing
                for case let cell as ConversationTitleCell in collectionView.visibleCells {
                    cell.setFullWidthMargins(trailingInset: trailing)
                }
                collectionView.collectionViewLayout.invalidateLayout()
            }
            let insets = selectionInsets(for: safeArea)
            // ChatInputPane clips at the window edges. Let checked rows extend under its bars.
            collectionView.clipsToBounds = !isInSelectionMode || insets == nil
            if compactSelectionInsets != insets {
                compactSelectionInsets = insets
                refreshVisibleRows(collectionView.indexPathsForVisibleItems)
            }
        }
    }

    private func selectionInsets(for safeArea: UIEdgeInsets) -> NSDirectionalEdgeInsets? {
        // Wide portrait also uses the stack, but keeps the inner display's tinted groups.
        guard traitCollection.horizontalSizeClass == .compact
            || traitCollection.verticalSizeClass == .compact else { return nil }
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        return NSDirectionalEdgeInsets(
            top: 0,
            leading: -(rtl ? safeArea.right : safeArea.left),
            bottom: 0,
            trailing: -(rtl ? safeArea.left : safeArea.right)
        )
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadConversations()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setSelectionModeEnabled(false)
    }

    private func updateSelection(of cell: ConversationTitleCell, at indexPath: IndexPath) {
        let selected = isInSelectionMode ? isChecked(at: indexPath.item) : indexPath == selectedRow
        AppInstrumentation.shared.event(
            "list.row.selection",
            input: [
                "row": "\(indexPath.item)",
                "selected": "\(selected)",
            ]
        )
        cell.applySelection(
            selected,
            showsCheckmark: isInSelectionMode,
            compactInsets: compactSelectionInsets,
            joinsPrevious: isChecked(at: indexPath.item - 1),
            joinsNext: isChecked(at: indexPath.item + 1)
        )
    }

    private func isChecked(at index: Int) -> Bool {
        guard index >= 0 else { return false }
        return collectionView.indexPathsForSelectedItems?.contains(IndexPath(
            item: index,
            section: 0
        )) == true
    }

    private func updateMultipleSelection(at row: IndexPath) {
        // The checkmark background joins adjacent checked rows.
        let neighbors = max(0, row.item - 1)...(row.item + 1)
        refreshVisibleRows(neighbors.map { IndexPath(item: $0, section: row.section) })
        updateTrashItem()
        onSelectionCountChange?(checkedConversationIDs.count)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        shouldBeginMultipleSelectionInteractionAt indexPath: IndexPath
    ) -> Bool {
        true
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        didBeginMultipleSelectionInteractionAt indexPath: IndexPath
    ) {
        setSelectionModeEnabled(true)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        didSelectItemAt indexPath: IndexPath
    ) {
        if isInSelectionMode {
            updateMultipleSelection(at: indexPath)
            return
        }
        collectionView.deselectItem(at: indexPath, animated: false)
        handleRowTap(at: indexPath)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        didDeselectItemAt indexPath: IndexPath
    ) {
        if isInSelectionMode {
            updateMultipleSelection(at: indexPath)
        }
    }
}

#Preview("Conversations") {
    let list = ChatListViewController(presentation: .stack, messageSession: ChatMessageSession())
    let pane = ChatInputPane(content: list)
    pane.title = "Conversations"
    return UINavigationController(rootViewController: pane)
}
