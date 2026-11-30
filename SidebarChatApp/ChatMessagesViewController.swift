import UIKit

final class ChatMessageSession {
    var messages: [String: [String]] = [:]
    var drafts: [String: String] = [:]
}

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

private final class ChatMessageCell: UICollectionViewCell {
    private static let textInset: CGFloat = 14
    private let bubble = UIView()
    private let bubbleBackground = UIView()
    private let messageLabel = UILabel()
    private let actionButton = UIButton(type: .custom)
    private var action: (() -> Void)?
    private lazy var actionHeight = bubble.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
    private lazy var animatedLabel: UILabel = {
        let label = UILabel()
        label.numberOfLines = 0
        label.isAccessibilityElement = false
        label.isHidden = true
        bubbleBackground.addSubview(label)
        return label
    }()
    private lazy var incomingAlignment = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor)
    private lazy var outgoingAlignment = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
    private lazy var maximumWidth = bubble.widthAnchor.constraint(lessThanOrEqualToConstant: 0)

    private lazy var backgroundLeading = bubbleBackground.leadingAnchor.constraint(equalTo: bubble.leadingAnchor)
    private lazy var backgroundTrailing = bubbleBackground.trailingAnchor.constraint(equalTo: bubble.trailingAnchor)
    private lazy var backgroundWidth = bubbleBackground.widthAnchor.constraint(equalToConstant: 0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubbleBackground.layer.cornerRadius = 16
        bubbleBackground.layer.cornerCurve = .continuous
        bubbleBackground.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bubbleBackground)
        bubble.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bubble)

        messageLabel.font = .preferredFont(forTextStyle: .body)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(messageLabel)

        let restingBackgroundWidth = bubbleBackground.widthAnchor.constraint(equalTo: bubble.widthAnchor)
        restingBackgroundWidth.priority = .defaultLow
        NSLayoutConstraint.activate([
            incomingAlignment,
            backgroundLeading,
            bubbleBackground.topAnchor.constraint(equalTo: bubble.topAnchor),
            bubbleBackground.bottomAnchor.constraint(equalTo: bubble.bottomAnchor),
            restingBackgroundWidth,
            bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor),
            bubble.topAnchor.constraint(equalTo: contentView.topAnchor),
            bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: Self.textInset),
            messageLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -Self.textInset),
            messageLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 9),
            messageLabel.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -9)
        ])

        actionButton.translatesAutoresizingMaskIntoConstraints = false
        actionButton.addAction(UIAction { [weak self] _ in self?.action?() }, for: .primaryActionTriggered)
        bubble.addSubview(actionButton)
        NSLayoutConstraint.activate([
            actionButton.leadingAnchor.constraint(equalTo: bubble.leadingAnchor),
            actionButton.trailingAnchor.constraint(equalTo: bubble.trailingAnchor),
            actionButton.topAnchor.constraint(equalTo: bubble.topAnchor),
            actionButton.bottomAnchor.constraint(equalTo: bubble.bottomAnchor)
        ])
    }

    func setTrailingBubbleInset(_ inset: CGFloat) {
        outgoingAlignment.constant = -inset
    }

    func setMaximumBubbleWidth(_ width: CGFloat) {
        finishAnimatedText()
        maximumWidth.constant = width
        maximumWidth.isActive = width > 0
    }

    func setBackgroundWidthLimit(_ limit: CGFloat?) {
        guard let limit else {
            backgroundWidth.constant = bubble.bounds.width
            return
        }
        let textWidth = messageLabel.sizeThatFits(
            CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        ).width
        backgroundWidth.constant = min(limit, ceil(textWidth) + 2 * Self.textInset)
        backgroundWidth.isActive = true
    }

    var visibleBubbleWidth: CGFloat {
        bubbleBackground.layer.presentation()?.bounds.width ?? bubbleBackground.bounds.width
    }

    func prepareForNarrowing(from width: CGFloat) {
        guard width > bubble.bounds.width + 1 else { return }
        backgroundWidth.constant = width
        backgroundWidth.isActive = true
        showAnimatedText(bubbleWidth: width)
    }

    // Keep cell height stable while drawing text at the currently visible width.
    func updateAnimatedText() {
        guard backgroundWidth.isActive else { return }
        let width = visibleBubbleWidth
        guard !animatedLabel.isHidden || width > bubble.bounds.width + 1 else { return }
        showAnimatedText(bubbleWidth: width)
    }

    private func showAnimatedText(bubbleWidth: CGFloat) {
        let width = bubbleWidth - 2 * Self.textInset
        if animatedLabel.isHidden {
            animatedLabel.font = messageLabel.font
            animatedLabel.text = messageLabel.text
            animatedLabel.textColor = messageLabel.textColor
            animatedLabel.isHidden = false
            messageLabel.alpha = 0
        }
        animatedLabel.frame = CGRect(x: Self.textInset, y: messageLabel.frame.minY,
                                     width: width, height: messageLabel.bounds.height)
    }

    func finishAnimatedText() {
        if backgroundWidth.isActive {
            animatedLabel.isHidden = true
            messageLabel.alpha = 1
            backgroundWidth.isActive = false
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        updateBubbleColor()
    }

    private func updateBubbleColor() {
        bubbleBackground.backgroundColor = outgoingAlignment.isActive
            ? tintColor
            : .secondarySystemFill
    }

    func configure(text: String, isOutgoing: Bool, action: (() -> Void)?) {
        incomingAlignment.isActive = false
        outgoingAlignment.isActive = false
        (isOutgoing ? outgoingAlignment : incomingAlignment).isActive = true
        backgroundLeading.isActive = false
        backgroundTrailing.isActive = false
        (isOutgoing ? backgroundTrailing : backgroundLeading).isActive = true
        updateBubbleColor()
        self.action = action
        actionButton.isHidden = action == nil
        actionButton.accessibilityLabel = action == nil ? nil : text
        actionHeight.isActive = action != nil
        messageLabel.text = text
        messageLabel.textColor = isOutgoing ? .white : (action == nil ? .label : .link)
        messageLabel.isAccessibilityElement = action == nil
        messageLabel.accessibilityValue = isOutgoing ? "送信" : "受信"
    }
}
