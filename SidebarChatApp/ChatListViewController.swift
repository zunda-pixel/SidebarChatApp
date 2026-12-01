import UIKit

final class ChatListViewController: UICollectionViewController {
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
    private weak var selectionNavigationItem: UINavigationItem?
    private lazy var selectItem = UIBarButtonItem(
        title: "Select",
        primaryAction: UIAction { [weak self] _ in
            self?.setSelectingConversations(true)
        }
    )
    private lazy var doneItem = UIBarButtonItem(
        systemItem: .done,
        primaryAction: UIAction { [weak self] _ in
            self?.setSelectingConversations(false)
        }
    )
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
    private lazy var selectionToolbar: UIToolbar = {
        let toolbar = UIToolbar()
        toolbar.items = [.flexibleSpace(), trashItem]
        toolbar.isHidden = true
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        return toolbar
    }()
    var onDeleteConversations: ((Set<String>) -> Void)?
    var selectedRow: IndexPath? {
        selectedTitle.flatMap { filteredChats.firstIndex(of: $0) }.map { IndexPath(item: $0, section: 0) }
    }

    private(set) lazy var searchField: UISearchTextField = {
        let field = UISearchTextField()
        field.placeholder = "Search"
        field.accessibilityLabel = "Search Conversations"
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
        reloadConversations()
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }

    private func reloadConversations() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let chats = messageSession.conversations
        let matches = query.isEmpty ? chats : chats.filter { $0.localizedStandardContains(query) }
        guard filteredChats != matches else { return }
        filteredChats = matches
        collectionView.reloadData()
    }

    func installSelectionControls(in host: UIViewController) {
        selectionNavigationItem = host.navigationItem
        host.navigationItem.rightBarButtonItem = selectItem
        guard !searchAtTop else { return }
        host.view.addSubview(selectionToolbar)
        NSLayoutConstraint.activate([
            selectionToolbar.leadingAnchor.constraint(equalTo: host.view.safeAreaLayoutGuide.leadingAnchor),
            selectionToolbar.trailingAnchor.constraint(equalTo: host.view.safeAreaLayoutGuide.trailingAnchor),
            selectionToolbar.bottomAnchor.constraint(equalTo: host.view.bottomAnchor, constant: -24),
            selectionToolbar.heightAnchor.constraint(equalToConstant: 50)
        ])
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
        searchField.resignFirstResponder()
        if searchAtTop {
            if !selecting { searchField.isHidden = false }
            let distance = searchField.frame.maxY
            UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.searchField.transform = selecting ? CGAffineTransform(translationX: 0, y: -distance) : .identity
            } completion: { [weak self] _ in
                guard let self, selectingConversations == selecting else { return }
                searchField.isHidden = selecting
                searchField.superview?.setNeedsLayout()
            }
        } else {
            searchField.isHidden = selecting
            searchField.superview?.setNeedsLayout()
            selectionToolbar.isHidden = !selecting
        }
        selectionNavigationItem?.rightBarButtonItems = selecting
            ? (searchAtTop ? [doneItem, trashItem] : [doneItem])
            : [selectItem]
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
            collectionView.contentOffset.y = offset - topInset
            collectionView.verticalScrollIndicatorInsets.top = topInset
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bottomBar = searchAtTop ? nil : (selectingConversations ? selectionToolbar : searchField)
        collectionView.reserveBottomSpace(for: bottomBar)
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
    let pane = ChatInputPane(content: list, inputBar: list.searchField, placement: .top)
    pane.title = "Conversations"
    return UINavigationController(rootViewController: pane)
}
