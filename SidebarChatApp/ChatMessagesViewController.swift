import UIKit

final class ChatMessagesViewController: UICollectionViewController {
    private static let horizontalInset: CGFloat = 20

    private struct Message {
        let text: String
        let isOutgoing: Bool
    }

    private var conversation: String?
    private var messages: [Message] = []
    private var maximumBubbleWidth: CGFloat = 0
    private let messageCell = UICollectionView.CellRegistration<ChatMessageCell, Message> { cell, _, message in
        cell.configure(text: message.text, isOutgoing: message.isOutgoing)
    }

    init() {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(48))
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 8
        section.contentInsets = .init(top: 16, leading: Self.horizontalInset, bottom: 16, trailing: Self.horizontalInset)
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout(section: section))
    }

    func updateSplitPaneWidth(_ width: CGFloat) {
        // Keep line breaks stable while the collection widens or narrows.
        let limit = floor((width - 2 * Self.horizontalInset) * ChatMessageCell.widthFraction)
        guard limit > 0, limit != maximumBubbleWidth else { return }
        maximumBubbleWidth = limit
        for case let cell as ChatMessageCell in collectionView.visibleCells {
            cell.setMaximumBubbleWidth(limit)
        }
        collectionView.collectionViewLayout.invalidateLayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.alwaysBounceVertical = true
        collectionView.allowsSelection = false
    }

    func showConversation(_ title: String?) {
        guard title != conversation else { return }
        conversation = title
        messages = title.map { title in
            [
                .init(text: "\(title)へようこそ。", isOutgoing: false),
                .init(text: "こんにちは！週末の予定はどうですか？", isOutgoing: true),
                .init(text: "土曜日なら空いています。駅の近くに新しいカフェができたので、行ってみませんか？", isOutgoing: false),
                .init(text: "いいですね。14時に駅の改札で待ち合わせましょう。", isOutgoing: true),
                .init(text: "了解です。お店の場所を送っておきますね。", isOutgoing: false),
                .init(text: "ありがとう。当日を楽しみにしています！", isOutgoing: true)
            ]
        } ?? []
        if isViewLoaded {
            collectionView.reloadData()
            collectionView.setContentOffset(.zero, animated: false)
        }
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        messages.count
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueConfiguredReusableCell(using: messageCell, for: indexPath, item: messages[indexPath.item])
        cell.setMaximumBubbleWidth(maximumBubbleWidth)
        return cell
    }
}

private final class ChatMessageCell: UICollectionViewCell {
    static let widthFraction: CGFloat = 0.78

    private let bubble = UIView()
    private let messageLabel = UILabel()
    private lazy var incomingAlignment = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor)
    private lazy var outgoingAlignment = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
    private lazy var maximumWidth = bubble.widthAnchor.constraint(lessThanOrEqualToConstant: 0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubble.layer.cornerRadius = 16
        bubble.layer.cornerCurve = .continuous
        bubble.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bubble)

        messageLabel.font = .preferredFont(forTextStyle: .body)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(messageLabel)

        NSLayoutConstraint.activate([
            incomingAlignment,
            bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: Self.widthFraction),
            bubble.topAnchor.constraint(equalTo: contentView.topAnchor),
            bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 14),
            messageLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -14),
            messageLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 9),
            messageLabel.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -9)
        ])

        messageLabel.isAccessibilityElement = true
    }

    func setMaximumBubbleWidth(_ width: CGFloat) {
        maximumWidth.constant = width
        maximumWidth.isActive = width > 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, isOutgoing: Bool) {
        incomingAlignment.isActive = false
        outgoingAlignment.isActive = false
        (isOutgoing ? outgoingAlignment : incomingAlignment).isActive = true
        bubble.backgroundColor = isOutgoing ? .systemBlue.withAlphaComponent(0.16) : .secondarySystemFill
        messageLabel.text = text
        messageLabel.accessibilityValue = isOutgoing ? "送信" : "受信"
    }
}
