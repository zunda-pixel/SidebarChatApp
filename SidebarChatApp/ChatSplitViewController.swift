import UIKit

final class ChatSplitViewController: UIViewController, UITabBarController.Sidebar.Delegate {
    private let columns = UIStackView()
    private let separator = UIView()
    private let list = ChatListViewController()
    private let listItem = UINavigationItem(title: "会話一覧")
    private lazy var sidebarButton = UIBarButtonItem(
        image: UIImage(systemName: "sidebar.left"),
        primaryAction: UIAction { [weak self] _ in
            self?.tabBarController?.sidebar.isHidden = false
        }
    )
    private var detail: UINavigationController?
    private var hasAppeared = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        columns.axis = .horizontal
        columns.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(columns)
        NSLayoutConstraint.activate([
            columns.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            columns.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            columns.topAnchor.constraint(equalTo: view.topAnchor),
            columns.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        let listColumn = UIView()
        columns.addArrangedSubview(listColumn)

        let listBar = UINavigationBar()
        listBar.translatesAutoresizingMaskIntoConstraints = false
        listColumn.addSubview(listBar)

        addChild(list)
        list.view.translatesAutoresizingMaskIntoConstraints = false
        listColumn.addSubview(list.view)
        NSLayoutConstraint.activate([
            listBar.topAnchor.constraint(equalTo: listColumn.safeAreaLayoutGuide.topAnchor, constant: 16),
            listBar.leadingAnchor.constraint(equalTo: listColumn.safeAreaLayoutGuide.leadingAnchor),
            listBar.trailingAnchor.constraint(equalTo: listColumn.safeAreaLayoutGuide.trailingAnchor),
            list.view.topAnchor.constraint(equalTo: listBar.bottomAnchor),
            list.view.leadingAnchor.constraint(equalTo: listColumn.leadingAnchor),
            list.view.trailingAnchor.constraint(equalTo: listColumn.trailingAnchor),
            list.view.bottomAnchor.constraint(equalTo: listColumn.bottomAnchor)
        ])
        list.didMove(toParent: self)

        sidebarButton.accessibilityLabel = "サイドバーを開く"
        listItem.leftBarButtonItem = sidebarButton
        listBar.items = [listItem]

        list.onSelectionChange = { [weak self] title in
            if let title {
                self?.showConversation(title)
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
        sidebar.delegate = self
        sidebar.isHidden = true
        listItem.leftBarButtonItem = sidebar.isHidden ? sidebarButton : nil
    }

    func tabBarController(
        _ tabBarController: UITabBarController,
        sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar,
        animator: any UITabBarController.Sidebar.Animating
    ) {
        animator.addCompletion { [weak self] in
            guard let self else { return }
            listItem.leftBarButtonItem = sidebar.isHidden ? sidebarButton : nil
        }
    }

    private func showConversation(_ title: String) {
        tabBarController?.sidebar.isHidden = true
        let conversation = makeDetail(title: title)
        if let detail {
            detail.setViewControllers([conversation], animated: false)
            return
        }

        let navigation = UINavigationController(rootViewController: conversation)
        addChild(navigation)

        separator.backgroundColor = .separator
        columns.addArrangedSubview(separator)
        columns.addArrangedSubview(navigation.view)
        navigation.view.widthAnchor.constraint(equalTo: columns.widthAnchor, multiplier: 0.58).isActive = true
        navigation.didMove(toParent: self)
        detail = navigation
    }

    private func closeConversation() {
        guard let detail else { return }
        detail.willMove(toParent: nil)
        separator.removeFromSuperview()
        detail.view.removeFromSuperview()
        detail.removeFromParent()
        self.detail = nil
        list.clearSelection()
        tabBarController?.sidebar.isHidden = false
    }

    private func makeDetail(title: String) -> UIViewController {
        let detail = UIViewController()
        detail.title = title
        detail.navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak self] _ in self?.closeConversation() }
        )
        detail.navigationItem.rightBarButtonItem?.accessibilityLabel = "会話を閉じる"
        detail.view.backgroundColor = .systemBackground

        let label = UILabel()
        label.text = "\(title)のプレビュー"
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        detail.view.addSubview(label)

        let safeArea = detail.view.safeAreaLayoutGuide
        let margins = detail.view.layoutMarginsGuide
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            label.centerYAnchor.constraint(equalTo: safeArea.centerYAnchor)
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
