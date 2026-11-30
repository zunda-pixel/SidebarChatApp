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
    private let chats = (1...20).map { "Sample Chat \($0)" }
    private lazy var filteredChats = chats
    private var selectedTitle: String?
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
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        filteredChats = query.isEmpty ? chats : chats.filter { $0.localizedStandardContains(query) }
        collectionView.reloadData()
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }
    var onSelectionChange: ((String?) -> Void)?
    var onScrollBeginDragging: (() -> Void)?
    var onScroll: (() -> Void)?

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        onScrollBeginDragging?()
    }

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

#Preview("Conversations") {
    let list = ChatListViewController(searchAtTop: true)
    let pane = ChatInputPane(content: list, inputBar: list.searchField, placement: .top)
    pane.title = "Conversations"
    return UINavigationController(rootViewController: pane)
}
