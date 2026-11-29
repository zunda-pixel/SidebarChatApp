import UIKit

final class ChatSplitViewController: UISplitViewController, UISplitViewControllerDelegate {
    init() {
        super.init(style: .doubleColumn)

        delegate = self
        preferredDisplayMode = .oneBesideSecondary

        let list = ChatListViewController()
        list.onSelect = { [weak self] title in
            self?.showDetailViewController(Self.makeDetail(title: title), sender: nil)
        }
        setViewController(UINavigationController(rootViewController: list), for: .primary)
        setViewController(Self.makeDetail(title: nil), for: .secondary)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init()")
    }

    func splitViewController(
        _ splitViewController: UISplitViewController,
        topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column
    ) -> UISplitViewController.Column {
        .primary
    }

    private static func makeDetail(title: String?) -> UINavigationController {
        let detail = UIViewController()
        detail.title = title ?? "会話"
        detail.view.backgroundColor = .systemBackground

        let label = UILabel()
        label.text = title.map { "\($0)のプレビュー" } ?? "会話を選択してください"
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
        return UINavigationController(rootViewController: detail)
    }
}

private final class ChatListViewController: UITableViewController {
    private let chats = ["サンプルチャット 1", "サンプルチャット 2", "サンプルチャット 3"]
    var onSelect: ((String) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "会話一覧"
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
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onSelect?(chats[indexPath.row])
    }
}
