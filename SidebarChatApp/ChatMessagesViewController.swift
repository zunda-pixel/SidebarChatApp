import UIKit
import UIKitCorePrivate

private final class ChatMessageLayout: UICollectionViewFlowLayout {
    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width || super.shouldInvalidateLayout(forBoundsChange: newBounds)
    }

    override func invalidationContext(forBoundsChange newBounds: CGRect) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forBoundsChange: newBounds)
        if newBounds.width != collectionView?.bounds.width {
            (context as? UICollectionViewFlowLayoutInvalidationContext)?.invalidateFlowLayoutDelegateMetrics = true
        }
        return context
    }
}

final class ChatMessagesViewController: UICollectionViewController, UICollectionViewDelegateFlowLayout {
    static let horizontalInset: CGFloat = 20

    enum ScrollPosition {
        case latest
        case message(id: ChatMessage.ID, distance: CGFloat)
    }

    private var pendingScrollPosition: ScrollPosition?
    private var scrollingToLatest = false
    private(set) var conversationID: Conversation.ID?
    private var messages: [ChatMessage] = []
    private static let verticalFlip = CGAffineTransform(scaleX: 1, y: -1)
    private var maximumBubbleWidth: CGFloat = 0
    private var trailingBubbleInset = ChatMessagesViewController.horizontalInset
    private lazy var sizingCell = ChatMessageCell()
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
        composer.onLayout = { [weak self] in
            guard let self, isViewLoaded else { return }
            updateMessageInsets()
        }
        composer.onSend = { [weak self] in self?.sendMessage() }
        composer.isHidden = conversationID == nil
        return composer
    }()

    private func updateDraft() {
        guard let conversationID else { return }
        messageSession.drafts[conversationID] = composer.text
    }

    private func sendMessage() {
        guard let conversationID else { return }
        let text = composer.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let message = messageSession.send(text, in: conversationID) else { return }
        messages.append(message)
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

    private lazy var messageCell = UICollectionView.CellRegistration<ChatMessageCell, ChatMessage> { [weak self] cell, _, message in
        self?.configure(cell, for: message)
    }

    private func configure(_ cell: ChatMessageCell, for message: ChatMessage) {
        cell.configure(
            text: message.text,
            isOutgoing: message.isOutgoing,
            action: message.opensMeetingPlace ? onOpenMeetingPlace : nil
        )
        cell.setMaximumBubbleWidth(maximumBubbleWidth)
        cell.setTrailingBubbleInset(trailingBubbleInset)
    }

    init() {
        let layout = ChatMessageLayout()
        layout.minimumLineSpacing = 8
        layout.sectionInset = .init(top: 16, left: Self.horizontalInset, bottom: 16, right: 0)
        super.init(collectionViewLayout: layout)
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
        collectionView.collectionViewLayout.invalidateLayout()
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
        guard isViewLoaded, conversationID != nil, let scrollView = collectionView else { return nil }
        if let pendingScrollPosition { return pendingScrollPosition }
        // The flipped collection starts at the composer edge.
        let edge = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        if edge <= 1 || (scrollingToLatest && scrollView._isAnimatingScroll) { return .latest }
        let layout = scrollView.collectionViewLayout
        let rows = scrollView.indexPathsForVisibleItems.compactMap { layout.layoutAttributesForItem(at: $0) }
        guard let anchor = rows.filter({ $0.frame.maxY > edge }).min(by: { $0.frame.minY < $1.frame.minY }) else {
            return nil
        }
        return .message(id: message(at: anchor.indexPath).id, distance: anchor.frame.minY - edge)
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
        case let .message(id, distance):
            guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
            let row = IndexPath(item: messages.count - 1 - index, section: 0)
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
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.collectionView.collectionViewLayout.invalidateLayout()
        }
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
        // Ignore conversion noise so UIKit can finish rubber-banding without an offset reset.
        let halfPixel = 0.5 / max(1, traitCollection.displayScale)
        guard abs(insets.top - previousInsets.top) >= halfPixel
                || abs(insets.bottom - previousInsets.bottom) >= halfPixel else { return }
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

    func showConversation(_ id: Conversation.ID?) {
        let conversation = id.flatMap { messageSession.conversation(withID: $0) }
        guard conversation?.id != conversationID else { return }
        conversationID = conversation?.id
        pendingScrollPosition = nil
        scrollingToLatest = false
        composer.isHidden = conversation == nil
        if conversation == nil { composer.endEditing(false) }
        composer.text = conversation.flatMap { messageSession.drafts[$0.id] } ?? ""
        messages = conversation.map { messageSession.history(for: $0) } ?? []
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

    private func message(at indexPath: IndexPath) -> ChatMessage {
        // Index zero is the latest message in the flipped collection.
        messages[messages.count - 1 - indexPath.item]
    }

    func collectionView(
        _ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        // Measure before scrolling so the flipped content extent stays fixed as cells appear.
        let width = max(1, collectionView.bounds.width - Self.horizontalInset)
        traitCollection.performAsCurrent {
            sizingCell.updateSizingFont(compatibleWith: traitCollection)
            configure(sizingCell, for: message(at: indexPath))
        }
        let size = sizingCell.contentView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        let scale = traitCollection.displayScale
        return CGSize(width: width, height: ceil(size.height * scale) / scale)
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let message = message(at: indexPath)
        let cell = collectionView.dequeueConfiguredReusableCell(using: messageCell, for: indexPath, item: message)
        cell.contentView.transform = Self.verticalFlip
        return cell
    }
}

#Preview("Message") {
    let messages = ChatMessagesViewController()
    let conversation = messages.messageSession.conversations[0]
    messages.sizesBubblesToView = true
    messages.messageSession.drafts[conversation.id] = "Message draft"
    messages.showConversation(conversation.id)
    let pane = ChatInputPane(content: messages, inputBar: messages.composer)
    pane.title = conversation.title
    messages.onOpenMeetingPlace = { [weak pane] in
        pane?.navigationController?.pushViewController(MeetingPlaceViewController(), animated: true)
    }
    return UINavigationController(rootViewController: pane)
}
