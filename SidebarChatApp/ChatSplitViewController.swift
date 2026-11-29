import UIKit
import UIKitCorePrivate

final class ChatNavigationBar: UINavigationBar {
    var didLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        didLayout?()
    }
}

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
        (navigationController?.navigationBar as? ChatNavigationBar)?.didLayout = { [weak self] in
            self?.alignDetailTitle()
        }

        split.preferredSplitBehavior = .tile
        split.preferredDisplayMode = .oneBesideSecondary
        split.displayModeButtonVisibility = .never
        split.presentsWithGesture = false
        split.preferredPrimaryColumnWidthFraction = 0.42
        split.minimumPrimaryColumnWidth = 0
        split.maximumPrimaryColumnWidth = .greatestFiniteMagnitude
        split.traitOverrides.horizontalSizeClass = .regular
        if split.responds(to: #selector(UISplitViewController._setShowsSeparators(_:))) {
            split._setShowsSeparators(true)
        }
        let primary = UINavigationController(rootViewController: listColumn)
        primary.setNavigationBarHidden(true, animated: false)
        split.setViewController(primary, for: .primary)

        attachList(to: self)

        separator.backgroundColor = .separator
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
        list.view.translatesAutoresizingMaskIntoConstraints = false
        parent.view.addSubview(list.view)
        let layout = parent.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            list.view.leadingAnchor.constraint(equalTo: parent.view.leadingAnchor),
            list.view.trailingAnchor.constraint(equalTo: parent.view.trailingAnchor),
            list.view.topAnchor.constraint(equalTo: layout.topAnchor),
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
        animator.addAnimations { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            if sidebar.isHidden {
                showPendingConversation()
            } else {
                clearConversation()
            }
            navigationController?.view.layoutIfNeeded()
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
    }

    private func alignDetailTitle() {
        guard let detail, let navigationView = navigationController?.view,
              detailTitle.isDescendant(of: navigationView),
              detail.view.isDescendant(of: navigationView),
              detailTitleConstraints.isEmpty else { return }

        let margins = detail.view.layoutMarginsGuide
        detailTitleConstraints = [
            detailTitle.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            detailTitle.trailingAnchor.constraint(lessThanOrEqualTo: margins.trailingAnchor)
        ]
        NSLayoutConstraint.activate(detailTitleConstraints)
        let position = separator.trailingAnchor.constraint(equalTo: detail.view.leadingAnchor)
        position.isActive = true
        separatorPosition = position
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
        guard detail == nil else {
            showConversation(title)
            return
        }
        view.layoutIfNeeded()
        UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.showConversation(title)
            self.navigationController?.view.layoutIfNeeded()
        }
    }

    private func showConversation(_ title: String) {
        detailTitle.text = title
        detailPreview.text = "\(title)のプレビュー"
        guard detail == nil else { return }

        detailTitle.font = .preferredFont(forTextStyle: .headline)
        detailTitle.adjustsFontForContentSizeCategory = true
        detailTitle.accessibilityTraits.insert(.header)
        detailTitle.translatesAutoresizingMaskIntoConstraints = false
        let titleContent = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 40))
        titleContent.addSubview(detailTitle)
        detailTitle.centerYAnchor.constraint(equalTo: titleContent.centerYAnchor).isActive = true
        let titleItem = UIBarButtonItem(customView: titleContent)
        titleItem.hidesSharedBackground = true
        navigationItem.centerItemGroups = [
            UIBarButtonItemGroup(barButtonItems: [titleItem], representativeItem: nil)
        ]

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
        attachList(to: listColumn)
        detail = conversation
    }

    private func closeConversation() {
        pendingConversation = nil
        clearConversation()
        tabBarController?.sidebar.isHidden = false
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
        navigationItem.centerItemGroups = []
        detailTitle.removeFromSuperview()
    }

    private func makeDetail() -> UIViewController {
        let detail = UIViewController()
        detail.view.backgroundColor = .systemBackground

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
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Chat")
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
        if cell.backgroundView == nil {
            let highlight = UIView()
            highlight.backgroundColor = .systemBlue.withAlphaComponent(0.16)
            cell.backgroundView = highlight
        }
        updateSelection(of: cell, at: indexPath)
        return cell
    }

    private func updateSelection(of cell: UITableViewCell, at indexPath: IndexPath) {
        let isSelected = indexPath == selectedRow
        cell.backgroundView?.isHidden = !isSelected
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
