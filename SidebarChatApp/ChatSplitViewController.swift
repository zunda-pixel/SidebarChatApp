import UIKit
import UIKitCorePrivate

final class ChatSplitViewController: UIViewController, UITabBarController.Sidebar.Delegate {
    private let split = UISplitViewController(style: .doubleColumn)
    private let listColumn = UIViewController()
    private let separator = UIView()
    private let list = ChatListViewController()
    private let detailTitle = UILabel()
    private let detailPreview = UILabel()
    private let detail = UIViewController()
    private var conversationIsSelected = false
    private var pendingConversation: String?
    private var sidebarTransition: UUID?
    private var detailTitleConstraints: [NSLayoutConstraint] = []
    private var separatorPosition: NSLayoutConstraint?
    private var hasAppeared = false
    private lazy var transitionControl = ConversationTransitionControl(chat: self)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.clipsToBounds = true
        navigationItem.title = "会話一覧"
        navigationItem.style = .editor

        split.preferredSplitBehavior = .tile
        split.preferredDisplayMode = .oneBesideSecondary
        split.displayModeButtonVisibility = .never
        split.presentsWithGesture = false
        split.preferredPrimaryColumnWidthFraction = 1
        split.minimumSecondaryColumnWidth = 0
        split.minimumPrimaryColumnWidth = 0
        split.maximumPrimaryColumnWidth = .greatestFiniteMagnitude
        split.traitOverrides.horizontalSizeClass = .regular
        if split.responds(to: #selector(UISplitViewController._setShowsSeparators(_:))) {
            split._setShowsSeparators(false)
        }
        let primary = UINavigationController(rootViewController: listColumn)
        primary.setNavigationBarHidden(true, animated: false)
        split.setViewController(primary, for: .primary)

        configureDetail()
        let secondary = UINavigationController(rootViewController: detail)
        secondary.setNavigationBarHidden(true, animated: false)
        split.setViewController(secondary, for: .secondary)

        addChild(split)
        split.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(split.view)
        NSLayoutConstraint.activate([
            split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            split.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            split.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        split.didMove(toParent: self)
        listColumn.addChild(list)
        list.view.translatesAutoresizingMaskIntoConstraints = false
        listColumn.view.addSubview(list.view)
        NSLayoutConstraint.activate([
            list.view.leadingAnchor.constraint(equalTo: listColumn.view.leadingAnchor),
            list.view.trailingAnchor.constraint(equalTo: listColumn.view.trailingAnchor),
            list.view.topAnchor.constraint(equalTo: listColumn.view.topAnchor),
            list.view.bottomAnchor.constraint(equalTo: listColumn.view.bottomAnchor)
        ])
        list.didMove(toParent: listColumn)

        detailTitle.font = .preferredFont(forTextStyle: .headline)
        detailTitle.adjustsFontForContentSizeCategory = true
        detailTitle.accessibilityTraits.insert(.header)
        detailTitle.translatesAutoresizingMaskIntoConstraints = false
        detailTitle.isHidden = true
        view.addSubview(detailTitle)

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

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let window = view.window {
            transitionControl.frame = window.bounds
            transitionControl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.addSubview(transitionControl)
        }
        guard !hasAppeared else { return }
        hasAppeared = true
        guard let sidebar = tabBarController?.sidebar else { return }
        sidebar.isHidden = true
        sidebar.delegate = self
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        transitionControl.removeFromSuperview()
    }

    fileprivate func conversationRowDuringTransition(at point: CGPoint, in window: UIWindow) -> IndexPath? {
        guard sidebarTransition != nil, let sidebar = tabBarController?.sidebar else { return nil }

        let listLayer = list.view.layer.presentation() ?? list.view.layer
        let windowLayer = window.layer.presentation() ?? window.layer
        let location = listLayer.convert(point, from: windowLayer)
        guard listLayer.bounds.contains(location), let row = list.tableView.indexPathForRow(at: location),
              !sidebar.isHidden || row == list.selectedRow else { return nil }
        return row
    }

    fileprivate func toggleConversationSelection(at row: IndexPath) {
        list.toggleSelection(at: row)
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
            view.layoutIfNeeded()
        }
        animator.addCompletion { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            sidebarTransition = nil
            if sidebar.isHidden {
                showPendingConversation()
            }
            if !conversationIsSelected {
                hideDetail()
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
        guard detail.view.isDescendant(of: view), detailTitleConstraints.isEmpty else { return }
        let margins = detail.view.layoutMarginsGuide
        detailTitleConstraints = [
            detailTitle.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: -34),
            detailTitle.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            detailTitle.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.58, constant: -20)
        ]
        NSLayoutConstraint.activate(detailTitleConstraints)
        detailPreview.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.58, constant: -40).isActive = true
    }

    private func alignSeparator() {
        guard list.view.isDescendant(of: view),
              separatorPosition?.isActive != true else { return }

        let position = separator.centerXAnchor.constraint(equalTo: list.view.trailingAnchor)
        position.isActive = true
        separatorPosition = position
        view.bringSubviewToFront(separator)
    }

    private func selectConversation(_ title: String) {
        if let sidebar = tabBarController?.sidebar, sidebarTransition != nil || !sidebar.isHidden {
            pendingConversation = title
            if !sidebar.isHidden {
                sidebar.isHidden = true
            }
            return
        }
        guard !conversationIsSelected else {
            showConversation(title)
            return
        }
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            self.showConversation(title)
            self.view.layoutIfNeeded()
        }
    }

    private func showConversation(_ title: String) {
        detailTitle.text = title
        detailPreview.text = "\(title)のプレビュー"
        conversationIsSelected = true
        detailTitle.isHidden = false
        detailPreview.isHidden = false
        detailTitle.alpha = 1
        detailPreview.alpha = 1
        separator.isHidden = false
        separator.alpha = 1
        split.preferredPrimaryColumnWidthFraction = 0.42
        alignDetailTitle()
        alignSeparator()
    }

    private func closeConversation() {
        pendingConversation = nil
        guard let sidebar = tabBarController?.sidebar, sidebar.isHidden else {
            clearConversation()
            hideDetail()
            return
        }
        sidebar.isHidden = false
    }

    private func clearConversation() {
        list.clearSelection()
        conversationIsSelected = false
        detailTitle.alpha = 0
        detailPreview.alpha = 0
        separator.alpha = 0
        split.preferredPrimaryColumnWidthFraction = 1
    }

    private func hideDetail() {
        detailTitle.isHidden = true
        detailPreview.isHidden = true
        separator.isHidden = true
    }

    private func configureDetail() {
        detail.view.backgroundColor = .systemBackground
        detail.view.clipsToBounds = true

        detailPreview.font = .preferredFont(forTextStyle: .body)
        detailPreview.adjustsFontForContentSizeCategory = true
        detailPreview.textColor = .secondaryLabel
        detailPreview.textAlignment = .center
        detailPreview.numberOfLines = 0
        detailPreview.isHidden = true
        detailPreview.translatesAutoresizingMaskIntoConstraints = false
        detail.view.addSubview(detailPreview)

        let safeArea = detail.view.safeAreaLayoutGuide
        let margins = detail.view.layoutMarginsGuide
        let centerPreview = detailPreview.centerXAnchor.constraint(equalTo: margins.centerXAnchor)
        centerPreview.priority = .defaultHigh
        NSLayoutConstraint.activate([
            centerPreview,
            detailPreview.leadingAnchor.constraint(greaterThanOrEqualTo: margins.leadingAnchor),
            detailPreview.centerYAnchor.constraint(equalTo: safeArea.centerYAnchor)
        ])
    }
}

private final class ConversationTransitionControl: UIControl {
    private weak var chat: ChatSplitViewController?
    private var trackedRow: IndexPath?
    private var touchOrigin = CGPoint.zero

    init(chat: ChatSplitViewController) {
        self.chat = chat
        super.init(frame: .zero)
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        conversationRow(at: point) != nil
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        touchOrigin = touch.location(in: self)
        trackedRow = conversationRow(at: touchOrigin)
        return trackedRow != nil
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let point = touch.location(in: self)
        return hypot(point.x - touchOrigin.x, point.y - touchOrigin.y) <= 10
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        defer { trackedRow = nil }
        guard let touch, let trackedRow, continueTracking(touch, with: event),
              conversationRow(at: touch.location(in: self)) == trackedRow else { return }
        chat?.toggleConversationSelection(at: trackedRow)
    }

    private func conversationRow(at point: CGPoint) -> IndexPath? {
        guard let window else { return nil }
        return chat?.conversationRowDuringTransition(at: convert(point, to: window), in: window)
    }
}

private final class ChatListViewController: UITableViewController {
    private let chats = (1...20).map { "サンプルチャット \($0)" }
    private(set) var selectedRow: IndexPath?
    var onSelectionChange: ((String?) -> Void)?

    func toggleSelection(at row: IndexPath) {
        setSelectedRow(selectedRow == row ? nil : row)
        onSelectionChange?(selectedRow.map { chats[$0.row] })
    }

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
        toggleSelection(at: indexPath)
    }
}
