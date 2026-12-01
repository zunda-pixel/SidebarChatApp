import UIKit
import UIKitCorePrivate

final class ChatMessagesViewController: UICollectionViewController {
    static let horizontalInset: CGFloat = 20

    private struct Message {
        let text: String
        let isOutgoing: Bool
        var opensMeetingPlace = false
    }

    enum ScrollPosition {
        case latest
        case message(row: IndexPath, distance: CGFloat)
    }

    private var pendingScrollPosition: ScrollPosition?
    private var scrollingToLatest = false
    private var conversation: String?
    private var messages: [Message] = []
    private static let verticalFlip = CGAffineTransform(scaleX: 1, y: -1)
    private var maximumBubbleWidth: CGFloat = 0
    private var trailingBubbleInset = ChatMessagesViewController.horizontalInset
    private var bubbleDisplayLink: CADisplayLink?
    private var composerTrailingConstraint: NSLayoutConstraint?
    private let titleFade = ChatTitleFadeView()
    private lazy var titleFadeHeight = titleFade.heightAnchor.constraint(equalToConstant: 0)
    var sizesBubblesToView = false
    var onOpenMeetingPlace: (() -> Void)?
    var onScroll: (() -> Void)?

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll?()
    }

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        scrollingToLatest = false
    }

    override func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        scrollingToLatest = false
    }

    var messageSession = ChatMessageSession()
    private(set) lazy var composer: ChatComposerView = {
        let composer = ChatComposerView()
        composer.onTextChanged = { [weak self] in self?.updateDraft() }
        composer.onSend = { [weak self] in self?.sendMessage() }
        composer.isHidden = conversation == nil
        return composer
    }()

    private func updateDraft() {
        guard let conversation else { return }
        messageSession.drafts[conversation] = composer.text
    }

    private func sendMessage() {
        guard let conversation else { return }
        let text = composer.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        messageSession.messages[conversation, default: []].append(text)
        messages.append(.init(text: text, isOutgoing: true))
        composer.text = ""
        updateDraft()
        let row = IndexPath(item: 0, section: 0)
        collectionView.insertItems(at: [row])
        collectionView.layoutIfNeeded()
        let animation = CASpringAnimation()
        let response = 0.6
        animation.mass = 1
        animation.stiffness = pow(2 * .pi / response, 2)
        animation.damping = 4 * .pi / response
        animation.duration = animation.settlingDuration
        scrollingToLatest = true
        collectionView._setContentOffset(
            CGPoint(x: collectionView.contentOffset.x, y: -collectionView.adjustedContentInset.top),
            animated: true, animationCurve: 3, animationAdjustsForContentOffsetDelta: false, animation: animation
        )
    }

    func configureMeetingPlaceTransition(for destination: UIViewController) {
        destination.preferredTransition = .zoom { [weak self] _ in
            guard let self, let index = messages.firstIndex(where: \.opensMeetingPlace) else { return nil }
            let row = IndexPath(item: messages.count - 1 - index, section: 0)
            return (collectionView.cellForItem(at: row) as? ChatMessageCell)?.bubbleBackground
        }
    }

    private lazy var messageCell = UICollectionView.CellRegistration<ChatMessageCell, Message> { [weak self] cell, _, message in
        cell.configure(
            text: message.text,
            isOutgoing: message.isOutgoing,
            action: message.opensMeetingPlace ? self?.onOpenMeetingPlace : nil
        )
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
        let position = scrollPosition()
        maximumBubbleWidth = limit
        guard isViewLoaded else { return }
        collectionView.reloadData()
        collectionView.collectionViewLayout.invalidateLayout()
        applyScrollPosition(position)
    }

    func scrollPosition() -> ScrollPosition? {
        guard isViewLoaded, conversation != nil, let scrollView = collectionView else { return nil }
        if let pendingScrollPosition { return pendingScrollPosition }
        // The flipped collection starts at the composer edge.
        let edge = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        if edge <= 1 || (scrollingToLatest && scrollView._isAnimatingScroll) { return .latest }
        let layout = scrollView.collectionViewLayout
        let rows = scrollView.indexPathsForVisibleItems.compactMap { layout.layoutAttributesForItem(at: $0) }
        guard let anchor = rows.filter({ $0.frame.maxY > edge }).min(by: { $0.frame.minY < $1.frame.minY }) else {
            return nil
        }
        return .message(row: anchor.indexPath, distance: anchor.frame.minY - edge)
    }

    func restoreScrollPosition(_ position: ScrollPosition?) {
        pendingScrollPosition = position
        if isViewLoaded { view.setNeedsLayout() }
    }

    private func applyScrollPosition(_ position: ScrollPosition?) {
        guard let position, collectionView.bounds.height > 0 else { return }
        collectionView.layoutIfNeeded()
        let inset = collectionView.adjustedContentInset
        let minimum = -inset.top
        let maximum = max(minimum, collectionView.contentSize.height - collectionView.bounds.height + inset.bottom)
        let target: CGFloat
        switch position {
        case .latest:
            target = minimum
        case let .message(row, distance):
            guard let frame = collectionView.layoutAttributesForItem(at: row)?.frame else { return }
            target = frame.minY - distance - inset.top
        }
        let offset = CGPoint(x: collectionView.contentOffset.x, y: min(maximum, max(minimum, target)))
        if scrollingToLatest && collectionView._isAnimatingScroll {
            collectionView.stopScrollingAndZooming()
        }
        scrollingToLatest = false
        if abs(collectionView.contentOffset.y - offset.y) > 0.5 {
            collectionView.setContentOffset(offset, animated: false)
        }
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
        collectionView.transform = Self.verticalFlip
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.topEdgeEffect.isHidden = true
        collectionView.bottomEdgeEffect.isHidden = true
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .interactive
        collectionView.allowsSelection = false
        _ = messageCell
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateMessageInsets()
        if sizesBubblesToView {
            updatePaneWidth(view.safeAreaLayoutGuide.layoutFrame.width)
        }
        if let pendingScrollPosition {
            self.pendingScrollPosition = nil
            applyScrollPosition(pendingScrollPosition)
        }
    }

    private func updateMessageInsets() {
        guard let host = collectionView.superview else { return }
        let viewport = collectionView.frame
        let safeFrame = host.safeAreaLayoutGuide.layoutFrame
        let titleBottom = navigationController.map { host.convert($0.navigationBar.bounds, from: $0.navigationBar).maxY }
            ?? safeFrame.minY
        let titleInset = max(0, max(titleBottom, safeFrame.minY) - viewport.minY)
        updateTitleFade(in: host, titleInset: titleInset)
        let composerFrame = host.convert(composer.bounds, from: composer)
        let composerOverlap = !composer.isHidden && viewport.intersects(composerFrame)
            ? viewport.maxY - composerFrame.minY : 0
        let insets = UIEdgeInsets(
            top: max(0, viewport.maxY - safeFrame.maxY, composerOverlap),
            left: 0,
            bottom: titleInset,
            right: 0
        )
        let previousInsets = collectionView.contentInset
        guard insets != previousInsets else { return }
        let position = scrollPosition()
        collectionView.contentInset = insets
        applyScrollPosition(position)
    }

    private func updateTitleFade(in host: UIView, titleInset: CGFloat) {
        // The native edge effect uses the collection's flipped coordinates.
        if titleFade.superview == nil {
            host.insertSubview(titleFade, aboveSubview: collectionView)
            NSLayoutConstraint.activate([
                titleFade.leadingAnchor.constraint(equalTo: collectionView.leadingAnchor),
                titleFade.trailingAnchor.constraint(equalTo: collectionView.trailingAnchor),
                titleFade.topAnchor.constraint(equalTo: collectionView.topAnchor),
                titleFadeHeight
            ])
        }
        titleFadeHeight.constant = titleInset + 12
        titleFade.updateColor((parent?.view.backgroundColor ?? .systemBackground).resolvedColor(with: traitCollection))
    }

    func showConversation(_ title: String?) {
        guard title != conversation else { return }
        conversation = title
        pendingScrollPosition = nil
        scrollingToLatest = false
        composer.isHidden = title == nil
        if title == nil { composer.endEditing(false) }
        composer.text = title.flatMap { messageSession.drafts[$0] } ?? ""
        messages = title.map { title in
            [
                .init(text: "Welcome to \(title).", isOutgoing: false),
                .init(text: "Hi! What are your plans for the weekend?", isOutgoing: true),
                .init(text: "I'm free on Saturday. A new cafe opened near the station. Want to try it?", isOutgoing: false),
                .init(text: "Sounds good. Let's meet at the station entrance at 2 p.m.", isOutgoing: true),
                .init(text: "Sure. I'll send you the cafe's location.", isOutgoing: false),
                .init(text: "Thanks! I'm looking forward to it.", isOutgoing: true),
                .init(text: "Open Meeting Place", isOutgoing: false, opensMeetingPlace: true),
                .init(text: "Got it. Is that the north entrance?", isOutgoing: true),
                .init(text: "Yes, by the ticket machines.", isOutgoing: false),
                .init(text: "Perfect. I'll be coming by train.", isOutgoing: true),
                .init(text: "Which line are you taking?", isOutgoing: false),
                .init(text: "The express. It gets in at 1:52.", isOutgoing: true),
                .init(text: "That's plenty of time. The cafe is a five-minute walk.", isOutgoing: false),
                .init(text: "Do we need a reservation?", isOutgoing: true),
                .init(text: "They don't take reservations, but there are usually seats after lunch.", isOutgoing: false),
                .init(text: "Have you tried anything there yet?", isOutgoing: true),
                .init(text: "I had the lemon cake last week.", isOutgoing: false),
                .init(text: "That sounds good. I'll try a slice.", isOutgoing: true),
                .init(text: "They make their own iced tea, too.", isOutgoing: false),
                .init(text: "Let's grab a table outside if it's sunny.", isOutgoing: true),
                .init(text: "Good idea. There's a covered patio if it rains.", isOutgoing: false),
                .init(text: "Want to stop by the bookstore afterward?", isOutgoing: true),
                .init(text: "Sure. I have a book to pick up there.", isOutgoing: false),
                .init(text: "What did you order?", isOutgoing: true),
                .init(text: "A guide to walking trails around the city.", isOutgoing: false),
                .init(text: "Bring it along. We can pick a trail for next time.", isOutgoing: true),
                .init(text: "Will do. See you Saturday!", isOutgoing: false),
                .init(text: "See you at two!", isOutgoing: true)
            ] + (messageSession.messages[title] ?? []).map { .init(text: $0, isOutgoing: true) }
        } ?? []
        if isViewLoaded {
            collectionView.reloadData()
            collectionView.setContentOffset(
                CGPoint(x: collectionView.contentOffset.x, y: -collectionView.contentInset.top), animated: false
            )
            view.setNeedsLayout()
        }
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        messages.count
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        // Index zero is the latest message in the flipped collection.
        let message = messages[messages.count - 1 - indexPath.item]
        let cell = collectionView.dequeueConfiguredReusableCell(using: messageCell, for: indexPath, item: message)
        cell.contentView.transform = Self.verticalFlip
        cell.setMaximumBubbleWidth(maximumBubbleWidth)
        cell.setTrailingBubbleInset(trailingBubbleInset)
        return cell
    }
}

#Preview("Message") {
    let messages = ChatMessagesViewController()
    let title = "Sample Chat 1"
    messages.sizesBubblesToView = true
    messages.messageSession.drafts[title] = "Message draft"
    messages.showConversation(title)
    let pane = ChatInputPane(content: messages, inputBar: messages.composer)
    pane.title = title
    messages.onOpenMeetingPlace = { [weak pane, weak messages] in
        let destination = MeetingPlaceViewController()
        messages?.configureMeetingPlaceTransition(for: destination)
        pane?.navigationController?.pushViewController(destination, animated: true)
    }
    return UINavigationController(rootViewController: pane)
}
