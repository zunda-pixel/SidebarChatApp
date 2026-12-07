import UIKit

/// Contact details for a conversation, laid out like the Messages contact card: a large picture
/// and name, call, video and mail buttons, a section picker and inset grouped settings.
final class ContactDetailViewController: UIViewController {
    /// The Messages contact card background: grouped in light appearance, a blue-tinted charcoal in dark.
    static let backgroundColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 24 / 255, green: 28 / 255, blue: 31 / 255, alpha: 1)
            : .systemGroupedBackground
    }
    /// The Messages contact card row background, one step lighter than ``backgroundColor``.
    static let rowBackgroundColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 51 / 255, green: 57 / 255, blue: 64 / 255, alpha: 1)
            : .secondarySystemGroupedBackground
    }

    enum Section: Int, CaseIterable {
        case header, phone, email, options, translation, contacts
    }

    enum Item: Hashable {
        case header
        case phone
        case email
        case toggle(Toggle)
        case showInContacts
    }

    enum Toggle: String, CaseIterable {
        case hideAlerts = "Hide Alerts"
        case readReceipts = "Send Read Receipts"
        case sharedWithYou = "Show in Shared with You"
        case focusStatus = "Share Focus Status"
        case autoTranslate = "Automatically Translate"
    }

    enum Tab: Int, CaseIterable {
        case info, backgrounds, photos, links

        var title: String {
            switch self {
            case .info: "Info"
            case .backgrounds: "Backgrounds"
            case .photos: "Photos"
            case .links: "Links"
            }
        }
    }

    let name: String
    let phoneNumber: String
    let email: String
    private let onClose: (() -> Void)?
    private var toggles: [Toggle: Bool] = [
        .hideAlerts: false, .readReceipts: true, .sharedWithYou: true, .focusStatus: true, .autoTranslate: false
    ]
    private var selectedTab = Tab.info
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    init(name: String, onClose: (() -> Void)? = nil) {
        self.name = name
        self.onClose = onClose
        let number = name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 100 }
        phoneNumber = String(format: "+1 (555) 01%02d", number)
        email = name.lowercased().split(separator: " ").joined(separator: ".") + "@example.com"
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Self.backgroundColor
        if let onClose {
            let close = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { _ in onClose() })
            close.accessibilityLabel = "Close"
            navigationItem.setLeftBarButton(close, animated: false)
        }
        navigationItem.setRightBarButton(editButtonItem, animated: false)
        collectionView.backgroundColor = .clear
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.accessibilityIdentifier = "Contact details"
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        configureDataSource()
        applySnapshot()
    }

    private static func rowBackground() -> UIBackgroundConfiguration {
        var background = UIBackgroundConfiguration.listCell()
        background.backgroundColor = rowBackgroundColor
        return background
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.backgroundColor = .clear
            configuration.showsSeparators = Section(rawValue: index) == .options
            let section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
            if Section(rawValue: index) == .header {
                section.contentInsets.top = 0
            }
            if self?.selectedTab != .info, Section(rawValue: index) == .header {
                section.contentInsets.bottom = 0
            }
            return section
        }
    }

    private func configureDataSource() {
        let header = UICollectionView.CellRegistration<ContactHeaderCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.configure(
                name: name,
                tab: selectedTab,
                actions: [
                    ("phone.fill", "Call", URL(string: "tel:\(phoneNumber.filter { $0.isNumber || $0 == "+" })")),
                    ("video.fill", "FaceTime", URL(string: "facetime:\(email)")),
                    ("envelope.fill", "Mail", URL(string: "mailto:\(email)"))
                ],
                onTabChange: { [weak self] tab in
                    self?.selectedTab = tab
                    self?.applySnapshot()
                }
            )
        }
        let value = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            guard let self else { return }
            var content = UIListContentConfiguration.subtitleCell()
            content.textProperties.font = .preferredFont(forTextStyle: .footnote)
            content.textProperties.color = .secondaryLabel
            content.secondaryTextProperties.font = .preferredFont(forTextStyle: .body)
            content.secondaryTextProperties.color = .label
            content.secondaryTextProperties.numberOfLines = 1
            content.secondaryTextProperties.lineBreakMode = .byTruncatingMiddle
            content.textToSecondaryTextVerticalPadding = 2
            let symbol: String
            switch item {
            case .phone:
                content.text = "mobile"
                content.secondaryText = phoneNumber
                symbol = "phone.fill"
            default:
                content.text = "email"
                content.secondaryText = email
                symbol = "envelope.fill"
            }
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
            let icon = UIImageView(image: UIImage(systemName: symbol))
            icon.tintColor = .tintColor
            cell.accessories = [.customView(configuration: .init(customView: icon, placement: .trailing()))]
        }
        let toggle = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            guard let self, case let .toggle(option) = item else { return }
            var content = UIListContentConfiguration.cell()
            content.text = option.rawValue
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
            let toggleSwitch = UISwitch()
            toggleSwitch.isOn = toggles[option] ?? false
            toggleSwitch.addAction(UIAction { [weak self, weak toggleSwitch] _ in
                self?.toggles[option] = toggleSwitch?.isOn
            }, for: .valueChanged)
            toggleSwitch.accessibilityLabel = option.rawValue
            cell.accessories = [.customView(configuration: .init(customView: toggleSwitch, placement: .trailing()))]
        }
        let link = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = "Show in Contacts"
            content.textProperties.color = .tintColor
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .header:
                collectionView.dequeueConfiguredReusableCell(using: header, for: indexPath, item: item)
            case .phone, .email:
                collectionView.dequeueConfiguredReusableCell(using: value, for: indexPath, item: item)
            case .toggle:
                collectionView.dequeueConfiguredReusableCell(using: toggle, for: indexPath, item: item)
            case .showInContacts:
                collectionView.dequeueConfiguredReusableCell(using: link, for: indexPath, item: item)
            }
        }
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.header])
        snapshot.appendItems([.header])
        if selectedTab == .info {
            snapshot.appendSections([.phone, .email, .options, .translation, .contacts])
            snapshot.appendItems([.phone], toSection: .phone)
            snapshot.appendItems([.email], toSection: .email)
            snapshot.appendItems(
                [.toggle(.hideAlerts), .toggle(.readReceipts), .toggle(.sharedWithYou), .toggle(.focusStatus)],
                toSection: .options
            )
            snapshot.appendItems([.toggle(.autoTranslate)], toSection: .translation)
            snapshot.appendItems([.showInContacts], toSection: .contacts)
        }
        dataSource.apply(snapshot, animatingDifferences: false)
    }
}

/// The contact picture, name, communication buttons and section picker.
private final class ContactHeaderCell: UICollectionViewCell {
    private let avatar = ConversationAvatarView(diameter: 84)
    private let nameLabel = UILabel()
    private let actions = UIStackView()
    private let tabs = UISegmentedControl(items: ContactDetailViewController.Tab.allCases.map(\.title))
    private let emptyLabel = UILabel()
    private var onTabChange: ((ContactDetailViewController.Tab) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundConfiguration = .clear()
        nameLabel.font = UIFont.preferredFont(forTextStyle: .title1).bold
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 0
        nameLabel.accessibilityTraits = .header
        actions.axis = .horizontal
        actions.spacing = 16
        tabs.apportionsSegmentWidthsByContent = true
        tabs.addAction(UIAction { [weak self] _ in
            guard let self, let tab = ContactDetailViewController.Tab(rawValue: tabs.selectedSegmentIndex) else { return }
            emptyLabel.text = tab == .info ? nil : "No \(tab.title)"
            emptyLabel.isHidden = tab == .info
            onTabChange?(tab)
        }, for: .valueChanged)
        emptyLabel.font = .preferredFont(forTextStyle: .body)
        emptyLabel.adjustsFontForContentSizeCategory = true
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.isHidden = true
        let stack = UIStackView(arrangedSubviews: [avatar, nameLabel, actions, tabs, emptyLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.setCustomSpacing(8, after: avatar)
        stack.setCustomSpacing(24, after: actions)
        stack.setCustomSpacing(48, after: tabs)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            nameLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        name: String,
        tab: ContactDetailViewController.Tab,
        actions items: [(symbol: String, label: String, url: URL?)],
        onTabChange: @escaping (ContactDetailViewController.Tab) -> Void
    ) {
        nameLabel.text = name
        tabs.selectedSegmentIndex = tab.rawValue
        emptyLabel.isHidden = tab == .info
        emptyLabel.text = tab == .info ? nil : "No \(tab.title)"
        self.onTabChange = onTabChange
        actions.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in items {
            var configuration = UIButton.Configuration.glass()
            configuration.cornerStyle = .capsule
            configuration.image = UIImage(systemName: item.symbol)
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .title3)
            configuration.baseForegroundColor = .label
            let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in
                guard let url = item.url else { return }
                UIApplication.shared.open(url)
            })
            button.accessibilityLabel = item.label
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 52),
                button.heightAnchor.constraint(equalTo: button.widthAnchor)
            ])
            actions.addArrangedSubview(button)
        }
    }
}

private extension UIFont {
    var bold: UIFont {
        fontDescriptor.withSymbolicTraits(.traitBold).map { UIFont(descriptor: $0, size: 0) } ?? self
    }
}

#Preview("Contact") {
    UINavigationController(rootViewController: ContactDetailViewController(name: "Alex Morgan", onClose: {}))
}
