import UIKit

final class ChatListViewController: UICollectionViewController, UISearchBarDelegate, UISearchControllerDelegate {
    var separatorsReachTrailingEdge = false {
        didSet {
            guard separatorsReachTrailingEdge != oldValue else { return }
            for case let cell as ConversationTitleCell in collectionView.visibleCells {
                cell.trailingSeparatorConstraint.isActive = separatorsReachTrailingEdge
            }
        }
    }
    private let messageSession: ChatMessageSession
    private lazy var filteredChats = messageSession.conversations
    private var selectedTitle: String?
    private var selectingConversations = false
    private var checkedTitles: Set<String> = []
    private weak var selectionHost: UIViewController?
    private lazy var selectItem = UIBarButtonItem(
        title: "Select",
        primaryAction: UIAction { [weak self] _ in
            self?.setSelectingConversations(true)
        }
    )
    private lazy var doneItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            systemItem: .done,
            primaryAction: UIAction { [weak self] _ in
                self?.setSelectingConversations(false)
            }
        )
        item.isSpringLoaded = true
        return item
    }()
    private lazy var trashItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "trash"),
            primaryAction: UIAction { [weak self] _ in
                self?.confirmDeletion()
            }
        )
        item.accessibilityLabel = "Delete Selected Conversations"
        return item
    }()
    var onDeleteConversations: ((Set<String>) -> Void)?
    var selectedRow: IndexPath? {
        selectedTitle.flatMap { filteredChats.firstIndex(of: $0) }.map { IndexPath(item: $0, section: 0) }
    }

    private var afterSearchDismissal: (() -> Void)?

    private lazy var searchController: UISearchController = {
        let controller = UISearchController(searchResultsController: nil)
        controller.obscuresBackgroundDuringPresentation = false
        controller.hidesNavigationBarDuringPresentation = false
        controller.searchBar.delegate = self
        controller.delegate = self
        controller.searchBar.placeholder = "Search"
        controller.searchBar.searchTextField.accessibilityLabel = "Search Conversations"
        return controller
    }()

    private(set) var searchText = ""

    func setSearchText(_ text: String) {
        guard searchText != text else { return }
        searchText = text
        searchController.searchBar.text = text
        filterConversations()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        guard afterSearchDismissal == nil, !selectingConversations else { return }
        setSearchText(searchText)
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        let action = afterSearchDismissal
        afterSearchDismissal = nil
        action?()
    }

    private func filterConversations() {
        guard reloadConversations() else { return }
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }

    @discardableResult
    private func reloadConversations() -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let chats = messageSession.conversations
        let matches = query.isEmpty ? chats : chats.filter { $0.localizedStandardContains(query) }
        guard filteredChats != matches else { return false }
        filteredChats = matches
        collectionView.reloadData()
        return true
    }

    func installSelectionControls(in host: UIViewController) {
        selectionHost = host
        host.definesPresentationContext = true
        host.navigationItem.setRightBarButton(selectItem, animated: false)
        host.navigationItem.preferredSearchBarPlacement = searchAtTop ? .stacked : .integrated
        host.navigationItem.hidesSearchBarWhenScrolling = false
        updateSearchPlacement(animated: false)
    }

    private func updateSearchPlacement(animated: Bool) {
        guard let host = selectionHost else { return }
        let item = host.navigationItem
        item.searchBarPlacementAllowsToolbarIntegration = !searchAtTop && !selectingConversations
        item.searchController = selectingConversations ? nil : searchController
        if !selectingConversations { searchController.searchBar.text = searchText }
        guard !searchAtTop else { return }
        host.setToolbarItems(
            selectingConversations ? [.flexibleSpace(), trashItem] : [item.searchBarPlacementBarButtonItem],
            animated: animated
        )
        host.navigationController?.setToolbarHidden(false, animated: animated)
    }

    private func setSelectingConversations(_ selecting: Bool) {
        guard selectingConversations != selecting else { return }
        selectingConversations = selecting
        checkedTitles.removeAll()
        if !selecting {
            for row in collectionView.indexPathsForSelectedItems ?? [] {
                collectionView.deselectItem(at: row, animated: false)
            }
        }
        collectionView.isEditing = selecting
        if selecting { searchController.isActive = false }
        updateSearchPlacement(animated: true)
        let items = selecting ? (searchAtTop ? [doneItem, trashItem] : [doneItem]) : [selectItem]
        selectionHost?.navigationItem.setRightBarButtonItems(items, animated: true)
        updateTrashItem()
        for row in collectionView.indexPathsForVisibleItems {
            if let cell = collectionView.cellForItem(at: row) as? ConversationTitleCell {
                updateSelection(of: cell, at: row)
            }
        }
        view.setNeedsLayout()
    }

    private func updateTrashItem() {
        let count = checkedTitles.count
        trashItem.isEnabled = count > 0
        trashItem.accessibilityValue = count == 1 ? "1 conversation selected" : "\(count) conversations selected"
    }

    private func confirmDeletion() {
        let titles = checkedTitles
        guard !titles.isEmpty else { return }
        let title = titles.count == 1 ? "Delete Conversation?" : "Delete \(titles.count) Conversations?"
        let confirmation = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        confirmation.popoverPresentationController?.sourceItem = trashItem
        confirmation.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        confirmation.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self else { return }
            if let selectedTitle, titles.contains(selectedTitle) {
                clearSelection()
            }
            messageSession.deleteConversations(titles)
            setSelectingConversations(false)
            reloadConversations()
            onDeleteConversations?(titles)
        })
        present(confirmation, animated: true)
    }
    var onSelectionChange: ((String?) -> Void)?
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
        guard filteredChats.indices.contains(row.item) else { return }
        let title = filteredChats[row.item]
        if selectingConversations {
            let checked = !checkedTitles.contains(title)
            if checked {
                collectionView.selectItem(at: row, animated: false, scrollPosition: [])
            } else {
                collectionView.deselectItem(at: row, animated: false)
            }
            setChecked(checked, at: row)
            return
        }
        setSelectedTitle(selectedTitle == title ? nil : title)
        if searchController.isActive {
            afterSearchDismissal = { [weak self] in
                guard let self else { return }
                searchController.searchBar.text = searchText
                onSelectionChange?(selectedTitle)
            }
            searchController.isActive = false
        } else {
            onSelectionChange?(selectedTitle)
        }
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
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (controller: ChatListViewController, _) in
            controller.collectionView.collectionViewLayout.invalidateLayout()
        }
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.topEdgeEffect.style = .soft
        collectionView.keyboardDismissMode = .interactive
        collectionView.allowsMultipleSelectionDuringEditing = true
        collectionView.backgroundColor = conversationPaneBackground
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
        let selected = selectingConversations ? checkedTitles.contains(filteredChats[indexPath.item]) : indexPath == selectedRow
        cell.applySelection(
            selected, showsCheckmark: selectingConversations,
            joinsPrevious: isChecked(at: indexPath.item - 1),
            joinsNext: isChecked(at: indexPath.item + 1)
        )
    }

    private func isChecked(at index: Int) -> Bool {
        filteredChats.indices.contains(index) && checkedTitles.contains(filteredChats[index])
    }

    private func setChecked(_ checked: Bool, at row: IndexPath) {
        guard filteredChats.indices.contains(row.item) else { return }
        let title = filteredChats[row.item]
        if checked {
            checkedTitles.insert(title)
        } else {
            checkedTitles.remove(title)
        }
        for index in (row.item - 1)...(row.item + 1) where filteredChats.indices.contains(index) {
            let affectedRow = IndexPath(item: index, section: row.section)
            if let cell = collectionView.cellForItem(at: affectedRow) as? ConversationTitleCell {
                updateSelection(of: cell, at: affectedRow)
            }
        }
        updateTrashItem()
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

    func visibleCell(for title: String) -> UICollectionViewCell? {
        guard let row = filteredChats.firstIndex(of: title) else { return nil }
        return collectionView.cellForItem(at: IndexPath(item: row, section: 0))
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if selectingConversations {
            setChecked(true, at: indexPath)
            return
        }
        collectionView.deselectItem(at: indexPath, animated: false)
        toggleSelection(at: indexPath)
    }

    override func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        if selectingConversations {
            setChecked(false, at: indexPath)
        }
    }
}

#Preview("Conversations") {
    let list = ChatListViewController(searchAtTop: true)
    let pane = ChatInputPane(content: list)
    pane.title = "Conversations"
    return UINavigationController(rootViewController: pane)
}
