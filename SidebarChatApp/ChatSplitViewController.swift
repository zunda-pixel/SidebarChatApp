import UIKit

final class ChatNavigationBar: UINavigationBar {
    var didLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        didLayout?()
    }
}

final class ChatSplitViewController: UIViewController, UITabBarController.Sidebar.Delegate {
    private let columns = UIStackView()
    private let separator = UIView()
    private let list = ChatListViewController()
    private let detailTitle = UILabel()
    private let detailPreview = UILabel()
    private var detail: UIViewController?
    private var pendingConversation: String?
    private var sidebarTransition: UUID?
    private var detailTitleConstraints: [NSLayoutConstraint] = []
    private var hasAppeared = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.title = "会話一覧"
        navigationItem.style = .editor
        (navigationController?.navigationBar as? ChatNavigationBar)?.didLayout = { [weak self] in
            self?.alignDetailTitle()
        }

        columns.axis = .horizontal
        columns.spacing = 1
        columns.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(columns)
        NSLayoutConstraint.activate([
            columns.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            columns.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            columns.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            columns.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        addChild(list)
        columns.addArrangedSubview(list.view)
        list.didMove(toParent: self)

        separator.backgroundColor = .separator
        separator.isUserInteractionEnabled = false
        separator.isHidden = true
        separator.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(separator)
        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: list.view.trailingAnchor),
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
            guard let self, !sidebar.isHidden else { return }
            clearConversation()
            if pendingConversation == nil {
                list.clearSelection()
            }
        }
        animator.addCompletion { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            sidebarTransition = nil
            guard sidebar.isHidden, let title = pendingConversation else { return }
            pendingConversation = nil
            showConversation(title)
        }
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
        let titleContent = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 40))
        titleContent.addSubview(detailTitle)
        detailTitle.centerYAnchor.constraint(equalTo: titleContent.centerYAnchor).isActive = true
        let titleItem = UIBarButtonItem(customView: titleContent)
        titleItem.hidesSharedBackground = true
        navigationItem.centerItemGroups = [
            UIBarButtonItemGroup(barButtonItems: [titleItem], representativeItem: nil)
        ]

        let conversation = makeDetail()
        detailTitle.alpha = 0
        conversation.view.alpha = 0
        addChild(conversation)
        separator.isHidden = false
        columns.addArrangedSubview(conversation.view)
        conversation.view.widthAnchor.constraint(equalTo: columns.widthAnchor, multiplier: 0.58).isActive = true
        conversation.didMove(toParent: self)
        detail = conversation

        // Lay out the shared navigation bar before revealing either detail label.
        navigationController?.view.layoutIfNeeded()
        alignDetailTitle()
        navigationController?.view.layoutIfNeeded()
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.detailTitle.alpha = 1
            conversation.view.alpha = 1
        }
    }

    private func closeConversation() {
        pendingConversation = nil
        clearConversation()
        tabBarController?.sidebar.isHidden = false
    }

    private func clearConversation() {
        guard let detail else { return }
        NSLayoutConstraint.deactivate(detailTitleConstraints)
        detailTitleConstraints.removeAll()
        detail.willMove(toParent: nil)
        separator.isHidden = true
        detail.view.removeFromSuperview()
        detail.removeFromParent()
        self.detail = nil
        navigationItem.centerItemGroups = []
        detailTitle.removeFromSuperview()
        list.clearSelection()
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
        tableView.reconfigureRows(at: changedRows)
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
        let isSelected = indexPath == selectedRow
        var background = UIBackgroundConfiguration.listCell()
        if isSelected {
            background.backgroundColor = .systemBlue.withAlphaComponent(0.16)
            cell.accessibilityTraits.insert(.selected)
        } else {
            cell.accessibilityTraits.remove(.selected)
        }
        cell.backgroundConfiguration = background
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        setSelectedRow(selectedRow == indexPath ? nil : indexPath)
        onSelectionChange?(selectedRow.map { chats[$0.row] })
    }
}
