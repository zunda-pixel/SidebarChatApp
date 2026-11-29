import UIKit
import UIKitCorePrivate

final class ChatSplitViewController: UIViewController, UITabBarController.Sidebar.Delegate {
    private let split = UISplitViewController(style: .doubleColumn)
    private let listColumn = UIViewController()
    private let separator = UIView()
    private let list = ChatListViewController()
    private let detailTitle = UILabel()
    private let detailPreview = UILabel()
    private var detail: UIViewController?
    private var pendingConversation: String?
    private var sidebarTransition: UUID?
    private var detailTitleConstraints: [NSLayoutConstraint] = []
    private var separatorPosition: NSLayoutConstraint?
    private var hasAppeared = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.title = "会話一覧"
        navigationItem.style = .editor

        split.preferredSplitBehavior = .tile
        split.preferredDisplayMode = .oneBesideSecondary
        split.displayModeButtonVisibility = .never
        split.presentsWithGesture = false
        split.preferredPrimaryColumnWidthFraction = 0.42
        split.minimumPrimaryColumnWidth = 0
        split.maximumPrimaryColumnWidth = .greatestFiniteMagnitude
        split.traitOverrides.horizontalSizeClass = .regular
        if split.responds(to: #selector(UISplitViewController._setShowsSeparators(_:))) {
            split._setShowsSeparators(false)
        }
        let primary = UINavigationController(rootViewController: listColumn)
        primary.setNavigationBarHidden(true, animated: false)
        split.setViewController(primary, for: .primary)

        attachList(to: self)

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

        list.onSelectionChange = { [weak self] title in
            if let title {
                self?.selectConversation(title)
            } else {
                self?.closeConversation()
            }
        }
    }

    private func attachList(to parent: UIViewController) {
        if list.parent != nil {
            list.willMove(toParent: nil)
            list.view.removeFromSuperview()
            list.removeFromParent()
        }
        parent.addChild(list)
        let bounds = parent.view.bounds
        let insets = parent.view.safeAreaInsets
        list.view.frame = bounds.inset(by: UIEdgeInsets(
            top: parent === self ? insets.top : 0,
            left: 0,
            bottom: 0,
            right: 0
        ))
        list.view.translatesAutoresizingMaskIntoConstraints = false
        parent.view.addSubview(list.view)
        let listTop = parent === self ? view.safeAreaLayoutGuide.topAnchor : parent.view.topAnchor
        NSLayoutConstraint.activate([
            list.view.leadingAnchor.constraint(equalTo: parent.view.leadingAnchor),
            list.view.trailingAnchor.constraint(equalTo: parent.view.trailingAnchor),
            list.view.topAnchor.constraint(equalTo: listTop),
            list.view.bottomAnchor.constraint(equalTo: parent.view.bottomAnchor)
        ])
        list.didMove(toParent: parent)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasAppeared else { return }
        hasAppeared = true
        guard let sidebar = tabBarController?.sidebar else { return }
        sidebar.isHidden = true
        sidebar.delegate = self
    }

    func tabBarController(
        _ tabBarController: UITabBarController,
        sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar,
        animator: any UITabBarController.Sidebar.Animating
    ) {
        let transition = UUID()
        sidebarTransition = transition
        if !sidebar.isHidden {
            clearConversation()
            view.layoutIfNeeded()
        }
        animator.addCompletion { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            sidebarTransition = nil
            if sidebar.isHidden {
                showPendingConversation()
            }
        }
    }

    private func showPendingConversation() {
        guard let title = pendingConversation else { return }
        pendingConversation = nil
        showConversation(title)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        alignDetailTitle()
        alignSeparator()
    }

    private func alignDetailTitle() {
        guard let detail, detail.view.isDescendant(of: view),
              detailTitleConstraints.isEmpty else { return }
        let margins = detail.view.layoutMarginsGuide
        detailTitleConstraints = [
            detailTitle.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: -34),
            detailTitle.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            detailTitle.trailingAnchor.constraint(lessThanOrEqualTo: margins.trailingAnchor)
        ]
        NSLayoutConstraint.activate(detailTitleConstraints)
    }

    private func alignSeparator() {
        guard detail != nil, list.parent === listColumn, list.view.isDescendant(of: view),
              separatorPosition?.isActive != true else { return }

        let position = separator.centerXAnchor.constraint(equalTo: list.view.trailingAnchor)
        position.isActive = true
        separatorPosition = position
        view.bringSubviewToFront(separator)
        separator.isHidden = false
    }

    private func selectConversation(_ title: String) {
        if let sidebar = tabBarController?.sidebar, sidebarTransition != nil || !sidebar.isHidden {
            pendingConversation = title
            if !sidebar.isHidden {
                sidebar.isHidden = true
            }
            return
        }
        showConversation(title)
    }

    private func showConversation(_ title: String) {
        detailTitle.text = title
        detailPreview.text = "\(title)のプレビュー"
        guard detail == nil else { return }

        detailTitle.font = .preferredFont(forTextStyle: .headline)
        detailTitle.adjustsFontForContentSizeCategory = true
        detailTitle.accessibilityTraits.insert(.header)
        detailTitle.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(detailTitle)
        let conversation = makeDetail()
        let secondary = UINavigationController(rootViewController: conversation)
        secondary.setNavigationBarHidden(true, animated: false)
        split.setViewController(secondary, for: .secondary)

        addChild(split)
        split.view.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(split.view, belowSubview: separator)
        NSLayoutConstraint.activate([
            split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            split.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            split.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        split.didMove(toParent: self)
        view.layoutIfNeeded()
        split.view.layoutIfNeeded()
        attachList(to: listColumn)

        detail = conversation
        alignDetailTitle()
        alignSeparator()
        view.layoutIfNeeded()

        let detailLeading = conversation.view.convert(conversation.view.bounds, to: view).minX
        let slideIn = CGAffineTransform(translationX: max(0, view.bounds.maxX - detailLeading), y: 0)
        detailTitle.transform = slideIn
        detailPreview.transform = slideIn
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.detailTitle.transform = .identity
            self.detailPreview.transform = .identity
        }
    }

    private func closeConversation() {
        pendingConversation = nil
        guard let sidebar = tabBarController?.sidebar, sidebar.isHidden else {
            clearConversation()
            return
        }
        sidebar.isHidden = false
    }

    private func clearConversation() {
        list.clearSelection()
        guard detail != nil else { return }
        NSLayoutConstraint.deactivate(detailTitleConstraints)
        detailTitleConstraints.removeAll()
        separatorPosition?.isActive = false
        separatorPosition = nil
        separator.isHidden = true
        attachList(to: self)
        split.willMove(toParent: nil)
        split.view.removeFromSuperview()
        split.removeFromParent()
        split.setViewController(nil, for: .secondary)
        self.detail = nil
        detailTitle.removeFromSuperview()
    }

    private func makeDetail() -> UIViewController {
        let detail = UIViewController()
        detail.view.backgroundColor = .systemBackground
        detail.view.clipsToBounds = true

        detailPreview.font = .preferredFont(forTextStyle: .body)
        detailPreview.adjustsFontForContentSizeCategory = true
        detailPreview.textColor = .secondaryLabel
        detailPreview.textAlignment = .center
        detailPreview.numberOfLines = 0
        detailPreview.translatesAutoresizingMaskIntoConstraints = false
        detail.view.addSubview(detailPreview)

        let safeArea = detail.view.safeAreaLayoutGuide
        let margins = detail.view.layoutMarginsGuide
        NSLayoutConstraint.activate([
            detailPreview.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            detailPreview.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            detailPreview.centerYAnchor.constraint(equalTo: safeArea.centerYAnchor)
        ])
        return detail
    }
}

private final class ChatListViewController: UITableViewController {
    private let chats = (1...20).map { "サンプルチャット \($0)" }
    private var selectedRow: IndexPath?
    var onSelectionChange: ((String?) -> Void)?

    func clearSelection() {
        setSelectedRow(nil)
    }

    private func setSelectedRow(_ row: IndexPath?) {
        guard row != selectedRow else { return }
        let changedRows = [selectedRow, row].compactMap { $0 }
        selectedRow = row
        for indexPath in changedRows {
            if let cell = tableView.cellForRow(at: indexPath) {
                updateSelection(of: cell, at: indexPath)
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.contentInsetAdjustmentBehavior = .never
        tableView.backgroundColor = .systemBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Chat")
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        tableView.contentInset.bottom = view.safeAreaInsets.bottom
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        chats.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Chat", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = chats[indexPath.row]
        cell.contentConfiguration = content
        cell.selectionStyle = .none
        cell.backgroundColor = .systemBackground
        if cell.backgroundView == nil {
            cell.backgroundView = UIView()
        }
        updateSelection(of: cell, at: indexPath)
        return cell
    }

    private func updateSelection(of cell: UITableViewCell, at indexPath: IndexPath) {
        let isSelected = indexPath == selectedRow
        cell.backgroundView?.backgroundColor = isSelected
            ? .systemBlue.withAlphaComponent(0.16)
            : .systemBackground
        if isSelected {
            cell.accessibilityTraits.insert(.selected)
        } else {
            cell.accessibilityTraits.remove(.selected)
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        setSelectedRow(selectedRow == indexPath ? nil : indexPath)
        onSelectionChange?(selectedRow.map { chats[$0.row] })
    }
}
