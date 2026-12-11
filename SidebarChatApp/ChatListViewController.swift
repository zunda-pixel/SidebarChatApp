import AnimationTesting
import UIKit
import UIKitCorePrivate

struct ConversationSearch: Equatable {
    enum Scope: Int, CaseIterable {
        case userName
        case messages

        var title: String {
            switch self {
            case .userName: "User Name"
            case .messages: "Messages"
            }
        }
    }

    var text = ""
    var scope: Scope = .userName

    var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

final class ChatListViewController: UICollectionViewController, UISearchBarDelegate, UISearchControllerDelegate {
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
    private var selectingConversations = false
    private var checkedConversationIDs: Set<Conversation.ID> {
        Set((collectionView.indexPathsForSelectedItems ?? []).compactMap { dataSource.itemIdentifier(for: $0) })
    }
    private weak var selectionHost: UIViewController?
    private var usesSeparateSelectBar = false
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
        let item = UIBarButtonItem(title: "Select", primaryAction: UIAction { [weak self] _ in
            self?.setSelectingConversations(true)
        })
        item.identifier = "chat.selectionAction"
        return item
    }()
    private lazy var doneItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            systemItem: .done,
            primaryAction: UIAction { [weak self] _ in
                self?.setSelectingConversations(false)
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
                self?.confirmDeletion()
            }
        )
        item.accessibilityLabel = "Delete Selected Conversations"
        return item
    }()
    var onDeleteConversations: ((Set<Conversation.ID>) -> Void)?
    var selectedRow: IndexPath? {
        selectedConversationID.flatMap { dataSource.indexPath(for: $0) }
    }

    private var afterSearchDismissal: (() -> Void)?

    private lazy var searchScopeControl: UISegmentedControl = {
        let control = UISegmentedControl(items: ConversationSearch.Scope.allCases.map(\.title))
        control.accessibilityIdentifier = "Conversation Search Scope"
        control.selectedSegmentIndex = search.scope.rawValue
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let self, let index = control?.selectedSegmentIndex,
                  let scope = ConversationSearch.Scope(rawValue: index) else { return }
            setSearch(ConversationSearch(text: search.text, scope: scope))
        }, for: .valueChanged)
        return control
    }()

    private lazy var searchScopePalette: (UIView & NavigationBarPalette)? = {
        let content = UIView()
        let control = searchScopeControl
        let topInset: CGFloat = 4
        let bottomInset: CGFloat = 12
        let height = Double(topInset + 44 + bottomInset)
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        content.insetsLayoutMarginsFromSafeArea = false
        let margins = content.layoutMarginsGuide
        let safeArea = content.safeAreaLayoutGuide
        control.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(control)
        let leading = control.leadingAnchor.constraint(equalTo: margins.leadingAnchor)
        let trailing = control.trailingAnchor.constraint(equalTo: margins.trailingAnchor)
        leading.priority = .defaultHigh
        trailing.priority = .defaultHigh
        NSLayoutConstraint.activate([
            leading,
            trailing,
            control.leadingAnchor.constraint(greaterThanOrEqualTo: safeArea.leadingAnchor),
            control.trailingAnchor.constraint(lessThanOrEqualTo: safeArea.trailingAnchor),
            control.topAnchor.constraint(equalTo: content.topAnchor, constant: topInset),
            control.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -bottomInset)
        ])
        let palette = makeNavigationBarPalette(contentView: content)
        palette?.preferredHeight = height
        palette?.minimumHeight = height
        palette?._displaysWhenSearchActive = true
        return palette
    }()

    private lazy var searchController: UISearchController = {
        let controller = UISearchController(searchResultsController: nil)
        controller.obscuresBackgroundDuringPresentation = false
        // Below the title, the focused search bar takes the navigation bar's place as UIKit does by default.
        controller.hidesNavigationBarDuringPresentation = searchAtTop
        controller.searchBar.delegate = self
        controller.delegate = self
        controller.searchBar.placeholder = "Search"
        controller.searchBar.searchTextField.accessibilityLabel = "Search Conversations"
        return controller
    }()

    private(set) var search = ConversationSearch()
    private var matchingMessagePreviews: [Conversation.ID: String] = [:]

    func setSearch(_ search: ConversationSearch) {
        guard self.search != search else { return }
        self.search = search
        if searchController.searchBar.text != search.text {
            searchController.searchBar.text = search.text
        }
        searchScopeControl.selectedSegmentIndex = search.scope.rawValue
        filterConversations()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        guard afterSearchDismissal == nil, !selectingConversations else { return }
        setSearch(ConversationSearch(text: searchText, scope: search.scope))
    }

    /// Reports whether the search field is focused, so the split can let UIKit present it.
    var onSearchPresentationChange: ((Bool) -> Void)?

    func willPresentSearchController(_ searchController: UISearchController) {
        onSearchPresentationChange?(true)
        selectionHost?.navigationItem._bottomPalette = searchScopePalette
    }

    func willDismissSearchController(_ searchController: UISearchController) {
        selectionHost?.navigationItem._bottomPalette = nil
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        onSearchPresentationChange?(false)
        let action = afterSearchDismissal
        afterSearchDismissal = nil
        if let action {
            action()
        } else {
            setSearch(ConversationSearch(text: searchController.searchBar.text ?? "", scope: search.scope))
        }
    }

    private func filterConversations() {
        guard reloadConversations() else { return }
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }

    @discardableResult
    private func reloadConversations() -> Bool {
        let query = search.query
        var previews: [Conversation.ID: String] = [:]
        let ids = messageSession.conversations.compactMap { conversation -> Conversation.ID? in
            guard !query.isEmpty else { return conversation.id }
            switch search.scope {
            case .userName:
                return conversation.title.localizedStandardContains(query) ? conversation.id : nil
            case .messages:
                guard let match = messageSession.history(for: conversation).last(where: {
                    $0.text.localizedStandardContains(query)
                }) else { return nil }
                previews[conversation.id] = match.text
                return conversation.id
            }
        }
        if !query.isEmpty, ids.isEmpty {
            var empty = UIContentUnavailableConfiguration.search()
            empty.text = "No Results"
            empty.secondaryText = "Check the spelling or try a new search."
            contentUnavailableConfiguration = empty
        } else {
            contentUnavailableConfiguration = nil
        }
        let currentIDs = dataSource.snapshot().itemIdentifiers
        let changedPreviews = ids.filter { matchingMessagePreviews[$0] != previews[$0] }
        matchingMessagePreviews = previews
        guard currentIDs != ids || !changedPreviews.isEmpty else { return false }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Conversation.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(ids)
        snapshot.reconfigureItems(changedPreviews.filter(Set(currentIDs).contains))
        dataSource.apply(snapshot, animatingDifferences: false)
        return currentIDs != ids
    }

    func installSelectionControls(in host: UIViewController, usesSeparateSelectBar: Bool = false) {
        selectionHost = host
        self.usesSeparateSelectBar = usesSeparateSelectBar
        host.definesPresentationContext = true
        host.navigationItem.preferredSearchBarPlacement = searchAtTop ? .stacked : .integrated
        host.navigationItem.hidesSearchBarWhenScrolling = searchAtTop
        updateNavigationItems(animated: false)
    }

    private func updateNavigationItems(animated: Bool, updatesToolbar: Bool = true) {
        guard let host = selectionHost else { return }
        let item = host.navigationItem
        if updatesToolbar { updateSelectionToolbar(animated: animated) }
        if usesSeparateSelectBar {
            item.setRightBarButtonItems([selectBarSpace], animated: false)
            selectBar.topItem?.setRightBarButton(selectingConversations ? doneItem : selectItem, animated: animated)
        } else {
            let doneItems = searchAtTop ? [trashItem, doneItem] : [doneItem]
            item.setRightBarButtonItems(selectingConversations ? doneItems : [selectItem], animated: animated)
        }
    }

    func suspendSelectionToolbar() {
        guard let host = selectionHost else { return }
        host.setToolbarItems([], animated: false)
        removeSearch(from: host.navigationItem)
    }

    func updateSelectionToolbar(animated: Bool) {
        guard let host = selectionHost else { return }
        let item = host.navigationItem
        let toolbarTransitionIdentifier = "chat.bottomControl"
        item.searchBarPlacementBarButtonItem.identifier = toolbarTransitionIdentifier
        trashItem.identifier = toolbarTransitionIdentifier
        if !selectingConversations {
            item.searchBarPlacementAllowsToolbarIntegration = !searchAtTop
            item.searchController = searchController
            searchController.searchBar.text = search.text
        }
        var toolbarItems: [UIBarButtonItem] = []
        if !searchAtTop {
            toolbarItems = selectingConversations
                ? [.flexibleSpace(), trashItem]
                : [item.searchBarPlacementBarButtonItem]
        }
        // Keep the outgoing search view attached until UIKit matches the toolbar items.
        host.setToolbarItems(toolbarItems, animated: animated)
        if selectingConversations { removeSearch(from: item) }
        host.navigationController?.setToolbarHidden(toolbarItems.isEmpty, animated: animated)
    }

    private func removeSearch(from item: UINavigationItem) {
        // Removing the controller before changing integration keeps search out of the header.
        item._bottomPalette = nil
        item.searchController = nil
        item.searchBarPlacementAllowsToolbarIntegration = false
    }

    private func setSelectingConversations(_ selecting: Bool) {
        guard selectingConversations != selecting else { return }
        selectingConversations = selecting
        if !selecting {
            for row in collectionView.indexPathsForSelectedItems ?? [] {
                collectionView.deselectItem(at: row, animated: false)
            }
        }
        if selecting { searchController.isActive = false }
        updateTrashItem()
        collectionView.layoutIfNeeded()
        let update = { (updatesToolbar: Bool) in
            self.updateNavigationItems(animated: !UIAccessibility.isReduceMotionEnabled, updatesToolbar: updatesToolbar)
            self.collectionView.isEditing = selecting
            for row in self.collectionView.indexPathsForVisibleItems {
                if let cell = self.collectionView.cellForItem(at: row) as? ConversationTitleCell {
                    self.updateSelection(of: cell, at: row)
                }
            }
            // Recalculate the native separator insets during the row animation.
            self.collectionView.collectionViewLayout.invalidateLayout()
            self.collectionView.layoutIfNeeded()
        }
        if let onSelectionModeChange {
            onSelectionModeChange(selecting ? checkedConversationIDs.count : nil, update)
        } else {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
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
        trashItem.accessibilityValue = count == 1 ? "1 conversation selected" : "\(count) conversations selected"
    }

    private func confirmDeletion() {
        confirmDeletion(of: checkedConversationIDs, from: trashItem)
    }

    private func confirmDeletion(of ids: Set<Conversation.ID>, from source: any UIPopoverPresentationControllerSourceItem) {
        guard !ids.isEmpty else { return }
        let title = ids.count == 1 ? "Delete Conversation?" : "Delete \(ids.count) Conversations?"
        let confirmation = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        confirmation.popoverPresentationController?.sourceItem = source
        confirmation.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        confirmation.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self else { return }
            if let selectedConversationID, ids.contains(selectedConversationID) {
                clearSelection()
            }
            messageSession.deleteConversations(ids)
            setSelectingConversations(false)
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
        guard !selectingConversations, let indexPath = indexPaths.first,
              let id = dataSource.itemIdentifier(for: indexPath) else { return nil }
        return UIContextMenuConfiguration(identifier: id as NSUUID, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                    guard let self, let row = self.dataSource.indexPath(for: id),
                          let cell = collectionView.cellForItem(at: row) else { return }
                    self.confirmDeletion(of: [id], from: cell)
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
        guard let id = configuration.identifier as? UUID, let row = dataSource.indexPath(for: id),
              let cell = collectionView.cellForItem(at: row) as? ConversationTitleCell else { return nil }
        let parameters = UIPreviewParameters()
        // Lift the row in the shape of its selection background, over an opaque background.
        parameters.visiblePath = cell.selectionOutline
        parameters.backgroundColor = liftedConversationBackground
        return UITargetedPreview(view: cell, parameters: parameters)
    }

    var onSelectionChange: ((Conversation.ID?) -> Void)?
    var onSelectionModeChange: ((Int?, @escaping (Bool) -> Void) -> Void)?
    var onMultipleSelectionChange: ((Int) -> Void)?
    var onScrollBeginDragging: (() -> Void)?
    var onScroll: (() -> Void)?

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        (tabBarController as? ConversationTabBarController)?.beginListDrag(scrollView)
        onScrollBeginDragging?()
    }

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        (tabBarController as? ConversationTabBarController)?.updateListDrag(scrollView)
        onScroll?()
    }

    func toggleSelection(at row: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: row) else { return }
        if selectingConversations {
            let checked = !isChecked(at: row.item)
            if checked {
                collectionView.selectItem(at: row, animated: false, scrollPosition: [])
            } else {
                collectionView.deselectItem(at: row, animated: false)
            }
            refreshSelection(at: row)
            return
        }
        setSelectedConversationID(selectedConversationID == id ? nil : id)
        if searchController.isActive {
            afterSearchDismissal = { [weak self] in
                guard let self else { return }
                searchController.searchBar.text = search.text
                onSelectionChange?(selectedConversationID)
            }
            searchController.isActive = false
        } else {
            onSelectionChange?(selectedConversationID)
        }
    }

    func selectConversation(_ id: Conversation.ID) {
        setSelectedConversationID(id)
    }

    func clearSelection() {
        setSelectedConversationID(nil)
    }

    private func setSelectedConversationID(_ id: Conversation.ID?) {
        guard id != selectedConversationID else { return }
        let previousRow = selectedRow
        selectedConversationID = id
        let changedRows = [previousRow, selectedRow].compactMap { $0 }
        for indexPath in changedRows {
            if let cell = collectionView.cellForItem(at: indexPath) as? ConversationTitleCell {
                updateSelection(of: cell, at: indexPath)
            }
        }
    }

    private lazy var cellRegistration = UICollectionView.CellRegistration<ConversationTitleCell, Conversation.ID> {
        [weak self] cell, _, id in
        guard let self else { return }
        let title = messageSession.conversation(withID: id)?.title ?? ""
        AppInstrumentation.shared.event("list.row.configure", input: ["conversation": title])
        cell.configure(name: title, preview: matchingMessagePreviews[id] ?? messageSession.latestMessage(for: id))
    }

    private lazy var dataSource = UICollectionViewDiffableDataSource<Int, Conversation.ID>(
        collectionView: collectionView
    ) { [weak self] collectionView, indexPath, id in
        guard let self else { return nil }
        let cell = collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: id)
        if searchAtTop { cell.setFullWidthMargins(trailingInset: fullWidthTrailingInset) }
        cell.setSeparatorExtendsToTrailingEdge(separatorsExtendToTrailingEdge)
        updateSelection(of: cell, at: indexPath)
        return cell
    }

    private let searchAtTop: Bool
    private var fullWidthTrailingInset: CGFloat = 20

    init(searchAtTop: Bool = false, messageSession: ChatMessageSession = ChatMessageSession()) {
        self.searchAtTop = searchAtTop
        self.messageSession = messageSession
        let configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, !selectingConversations,
                  let id = dataSource.itemIdentifier(for: indexPath) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, completion in
                completion(false)
                guard let self, let row = dataSource.indexPath(for: id),
                      let cell = collectionView.cellForItem(at: row) else { return }
                confirmDeletion(of: [id], from: cell)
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
            if let self, searchAtTop {
                let trailing = fullWidthTrailingInset
                separator.topSeparatorInsets.trailing = trailing
                separator.bottomSeparatorInsets.trailing = trailing
            }
            return separator
        }
        collectionView.setCollectionViewLayout(
            UICollectionViewCompositionalLayout.list(using: configuration), animated: false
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
        for name in [ChatMessageSession.didSendMessage, ChatMessageSession.didDeleteMessage] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(latestMessageChanged(_:)), name: name, object: messageSession
            )
        }
        _ = cellRegistration
        reloadConversations()
    }

    @objc private func latestMessageChanged(_ notification: Notification) {
        if search.scope == .messages, !search.query.isEmpty {
            reloadConversations()
            return
        }
        guard let id = notification.userInfo?["conversationID"] as? Conversation.ID,
              let indexPath = dataSource.indexPath(for: id),
              let cell = collectionView.cellForItem(at: indexPath) as? ConversationTitleCell else { return }
        cell.updatePreview(messageSession.latestMessage(for: id))
    }

    private var hasCollapsedSearch = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard searchAtTop, !hasCollapsedSearch else { return }
        hasCollapsedSearch = true
        // UIKit leaves the bar open over a list that manages its own top inset.
        let top = -collectionView.contentInset.top
        if collectionView.contentOffset.y <= top {
            collectionView.setContentOffset(
                CGPoint(x: collectionView.contentOffset.x, y: top + searchController.searchBar.frame.height),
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
                CGPoint(x: collectionView.contentOffset.x, y: offset - topInset), animated: false
            )
            collectionView.verticalScrollIndicatorInsets.top = topInset
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        collectionView.reserveBottomSpace()
        if searchAtTop {
            // The collection already sits inside the pane's safe area. Avoid
            // adding the standard trailing margin a second time beside its bar.
            let trailing = max(0, 20 - (navigationController?.view.safeAreaInsets.right ?? 0))
            if trailing != fullWidthTrailingInset {
                fullWidthTrailingInset = trailing
                for case let cell as ConversationTitleCell in collectionView.visibleCells {
                    cell.setFullWidthMargins(trailingInset: trailing)
                }
                collectionView.collectionViewLayout.invalidateLayout()
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadConversations()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if selectingConversations {
            setSelectingConversations(false)
        }
    }

    private func updateSelection(of cell: ConversationTitleCell, at indexPath: IndexPath) {
        let selected = selectingConversations ? isChecked(at: indexPath.item) : indexPath == selectedRow
        AppInstrumentation.shared.event("list.row.selection", input: [
            "row": "\(indexPath.item)", "selected": "\(selected)",
        ])
        cell.applySelection(
            selected, showsCheckmark: selectingConversations,
            joinsPrevious: isChecked(at: indexPath.item - 1),
            joinsNext: isChecked(at: indexPath.item + 1)
        )
    }

    private func isChecked(at index: Int) -> Bool {
        guard index >= 0 else { return false }
        return collectionView.indexPathsForSelectedItems?.contains(IndexPath(item: index, section: 0)) == true
    }

    private func refreshSelection(at row: IndexPath) {
        for index in (row.item - 1)...(row.item + 1) where index >= 0 {
            let affectedRow = IndexPath(item: index, section: row.section)
            if let cell = collectionView.cellForItem(at: affectedRow) as? ConversationTitleCell {
                updateSelection(of: cell, at: affectedRow)
            }
        }
        updateTrashItem()
        onMultipleSelectionChange?(checkedConversationIDs.count)
    }

    override func collectionView(
        _ collectionView: UICollectionView, shouldBeginMultipleSelectionInteractionAt indexPath: IndexPath
    ) -> Bool {
        true
    }

    override func collectionView(
        _ collectionView: UICollectionView, didBeginMultipleSelectionInteractionAt indexPath: IndexPath
    ) {
        setSelectingConversations(true)
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if selectingConversations {
            refreshSelection(at: indexPath)
            return
        }
        collectionView.deselectItem(at: indexPath, animated: false)
        toggleSelection(at: indexPath)
    }

    override func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        if selectingConversations {
            refreshSelection(at: indexPath)
        }
    }
}

#Preview("Conversations") {
    let list = ChatListViewController(searchAtTop: true)
    let pane = ChatInputPane(content: list)
    pane.title = "Conversations"
    return UINavigationController(rootViewController: pane)
}
