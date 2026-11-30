import UIKit

final class ChatMessagesViewController: UICollectionViewController {
    static let horizontalInset: CGFloat = 20

    private struct Message {
        let text: String
        let isOutgoing: Bool
        var opensMeetingPlace = false
    }

    private var conversation: String?
    private var messages: [Message] = []
    private var maximumBubbleWidth: CGFloat = 0
    private var trailingBubbleInset = ChatMessagesViewController.horizontalInset
    private var bubbleDisplayLink: CADisplayLink?
    private var composerTrailingConstraint: NSLayoutConstraint?
    var sizesBubblesToView = false
    var onOpenMeetingPlace: (() -> Void)?
    var onScroll: (() -> Void)?

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll?()
    }
    var messageSession = ChatMessageSession()
    let textField = UITextField()
    private let sendButton = UIButton(type: .system)

    private(set) lazy var composer: UIView = {
        textField.placeholder = "メッセージ"
        textField.accessibilityLabel = "メッセージ"
        textField.adjustsFontForContentSizeCategory = true
        textField.font = .preferredFont(forTextStyle: .body)
        textField.returnKeyType = .send
        textField.addAction(UIAction { [weak self] _ in self?.updateDraft() }, for: .editingChanged)
        textField.addAction(UIAction { [weak self] _ in self?.sendMessage() }, for: .editingDidEndOnExit)
        var sendStyle = UIButton.Configuration.filled()
        sendStyle.image = UIImage(systemName: "arrow.up")
        sendStyle.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        sendStyle.baseForegroundColor = .white
        sendStyle.cornerStyle = .fixed
        sendStyle.background.cornerRadius = 14
        sendStyle.background.backgroundInsets = .init(top: 8, leading: 3, bottom: 8, trailing: 3)
        sendStyle.contentInsets = .init(top: 0, leading: 0, bottom: 0, trailing: 0)
        sendButton.configuration = sendStyle
        sendButton.accessibilityLabel = "送信"
        sendButton.isHidden = true
        let sendWidth = sendButton.widthAnchor.constraint(equalToConstant: 44)
        sendWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            sendWidth,
            sendButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        sendButton.addAction(UIAction { [weak self] _ in self?.sendMessage() }, for: .primaryActionTriggered)

        let bar = UIView()
        let background = UIVisualEffectView(effect: UIGlassEffect())
        background.cornerConfiguration = .capsule()
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(background)
        // Keep the 44 pt controls tappable around the 41 pt glass capsule.
        let glassInset: CGFloat = 1.5
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            background.topAnchor.constraint(equalTo: bar.topAnchor, constant: glassInset),
            background.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -glassInset)
        ])
        let content = UIStackView(arrangedSubviews: [textField, sendButton])
        content.isLayoutMarginsRelativeArrangement = true
        content.insetsLayoutMarginsFromSafeArea = false
        content.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 4)
        content.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            content.topAnchor.constraint(equalTo: bar.topAnchor),
            content.bottomAnchor.constraint(equalTo: bar.bottomAnchor)
        ])
        bar.isHidden = conversation == nil
        return bar
    }()

    private func updateDraft() {
        guard let conversation else { return }
        let text = textField.text ?? ""
        messageSession.drafts[conversation] = text
        updateSendButtonVisibility()
    }

    private func updateSendButtonVisibility() {
        sendButton.isHidden = (textField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendMessage() {
        guard let conversation else { return }
        let text = (textField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        messageSession.messages[conversation, default: []].append(text)
        messages.append(.init(text: text, isOutgoing: true))
        textField.text = nil
        updateDraft()
        let row = IndexPath(item: messages.count - 1, section: 0)
        collectionView.insertItems(at: [row])
        collectionView.layoutIfNeeded()
        collectionView.scrollToItem(at: row, at: .bottom, animated: true)
    }

    private lazy var messageCell = UICollectionView.CellRegistration<ChatMessageCell, Message> { [weak self] cell, _, message in
        cell.configure(text: message.text, isOutgoing: message.isOutgoing,
                       action: message.opensMeetingPlace ? self?.onOpenMeetingPlace : nil)
    }

    init() {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(48))
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 8
        section.contentInsets = .init(top: 16, leading: Self.horizontalInset, bottom: 16, trailing: 0)
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout(section: section))
    }

    func alignComposerTrailing(_ constraint: NSLayoutConstraint) {
        composerTrailingConstraint = constraint
        constraint.constant = -trailingBubbleInset
    }

    func setVerticalToolbarVisible(_ visible: Bool) {
        let inset = visible ? 0 : Self.horizontalInset
        guard inset != trailingBubbleInset else { return }
        trailingBubbleInset = inset
        composerTrailingConstraint?.constant = -inset
        guard isViewLoaded else { return }
        for case let cell as ChatMessageCell in collectionView.visibleCells {
            cell.setTrailingBubbleInset(inset)
        }
    }

    private func bubbleWidthLimit(for paneWidth: CGFloat) -> CGFloat {
        floor(min(paneWidth * 0.80, paneWidth - 2 * Self.horizontalInset))
    }

    func updatePaneWidth(_ width: CGFloat) {
        let limit = bubbleWidthLimit(for: width)
        guard limit > 0, limit != maximumBubbleWidth else { return }
        maximumBubbleWidth = limit
        guard isViewLoaded else { return }
        collectionView.reloadData()
        collectionView.collectionViewLayout.invalidateLayout()
    }

    func resizeBubbleBackgrounds(expandingTo paneWidth: CGFloat?) {
        let limit = paneWidth.map { bubbleWidthLimit(for: $0) }
        for case let cell as ChatMessageCell in collectionView.visibleCells {
            cell.setBackgroundWidthLimit(limit)
        }
        collectionView.layoutIfNeeded()
        if bubbleDisplayLink == nil {
            let displayLink = CADisplayLink(target: self, selector: #selector(updateAnimatedBubbleText))
            displayLink.add(to: .main, forMode: .common)
            bubbleDisplayLink = displayLink
        }
    }

    @objc private func updateAnimatedBubbleText() {
        for case let cell as ChatMessageCell in collectionView.visibleCells {
            cell.updateAnimatedText()
        }
    }

    func finishBubbleResize() {
        bubbleDisplayLink?.invalidate()
        bubbleDisplayLink = nil
        guard isViewLoaded else { return }
        for case let cell as ChatMessageCell in collectionView.visibleCells {
            cell.finishAnimatedText()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        finishBubbleResize()
    }

    func prepareForNarrowerPane(_ width: CGFloat) {
        guard bubbleWidthLimit(for: width) != maximumBubbleWidth else { return }
        let widths = collectionView.indexPathsForVisibleItems.reduce(into: [IndexPath: CGFloat]()) { widths, indexPath in
            if let cell = collectionView.cellForItem(at: indexPath) as? ChatMessageCell {
                widths[indexPath] = cell.visibleBubbleWidth
            }
        }
        // Reserve enough height for the narrow text while keeping the starting line breaks.
        updatePaneWidth(width)
        collectionView.layoutIfNeeded()
        for (indexPath, width) in widths {
            if let cell = collectionView.cellForItem(at: indexPath) as? ChatMessageCell {
                cell.prepareForNarrowing(from: width)
            }
        }
        collectionView.layoutIfNeeded()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        collectionView.topEdgeEffect.style = .soft
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .interactive
        collectionView.allowsSelection = false
        _ = messageCell
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        collectionView.reserveBottomSpace(for: composer)
        if sizesBubblesToView {
            updatePaneWidth(view.safeAreaLayoutGuide.layoutFrame.width)
        }
    }

    func showConversation(_ title: String?) {
        guard title != conversation else { return }
        conversation = title
        composer.isHidden = title == nil
        if title == nil { textField.resignFirstResponder() }
        textField.text = title.flatMap { messageSession.drafts[$0] }
        updateSendButtonVisibility()
        messages = title.map { title in
            [
                .init(text: "\(title)へようこそ。", isOutgoing: false),
                .init(text: "こんにちは！週末の予定はどうですか？", isOutgoing: true),
                .init(text: "土曜日なら空いています。駅の近くに新しいカフェができたので、行ってみませんか？", isOutgoing: false),
                .init(text: "いいですね。14時に駅の改札で待ち合わせましょう。", isOutgoing: true),
                .init(text: "了解です。お店の場所を送っておきますね。", isOutgoing: false),
                .init(text: "ありがとう。当日を楽しみにしています！", isOutgoing: true),
                .init(text: "待ち合わせ場所を開く", isOutgoing: false, opensMeetingPlace: true)
            ] + (messageSession.messages[title] ?? []).map { .init(text: $0, isOutgoing: true) }
        } ?? []
        if isViewLoaded {
            collectionView.reloadData()
            collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
        }
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        messages.count
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueConfiguredReusableCell(using: messageCell, for: indexPath, item: messages[indexPath.item])
        cell.setMaximumBubbleWidth(maximumBubbleWidth)
        cell.setTrailingBubbleInset(trailingBubbleInset)
        return cell
    }
}

#Preview("メッセージ") {
    let messages = ChatMessagesViewController()
    let title = "サンプルチャット 1"
    messages.sizesBubblesToView = true
    messages.messageSession.drafts[title] = "メッセージの下書き"
    messages.showConversation(title)
    let pane = ChatInputPane(content: messages, inputBar: messages.composer)
    pane.title = title
    messages.onOpenMeetingPlace = { [weak pane] in
        pane?.navigationController?.pushViewController(MeetingPlaceViewController(), animated: true)
    }
    return UINavigationController(rootViewController: pane)
}
