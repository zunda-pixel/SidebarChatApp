import AnimationTesting
import UIKit
import UIKitCorePrivate

final class ChatMessagesViewController: UICollectionViewController, UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate,
    UIKitCorePrivateContextMenuInteractionDelegate
{
    static let horizontalInset: CGFloat = 20

    enum ScrollPosition {
        case latest
        /// Scrolled to the oldest message. Resizing changes the rows' heights, and the list
        /// stays at this end instead of following a row near the composer.
        case oldest
        case message(id: ChatMessage.ID, distance: CGFloat)
    }

    private var pendingScrollPosition: ScrollPosition?
    /// The reading position to keep while the pane resizes. The rows are laid out more than once
    /// on the way to the new width, and each pass can move the row being read.
    private var resizingScrollPosition: ScrollPosition?
    private(set) var conversationID: Conversation.ID?
    private let presentation: ChatPresentation
    private let messageSession: ChatMessageSession
    private var messages: [ChatMessage] = []
    private static let verticalFlip = CGAffineTransform(scaleX: 1, y: -1)
    private var maximumBubbleWidth: CGFloat = 0
    private var trailingBubbleInset = ChatMessagesViewController.horizontalInset
    private let measurer = ChatMessageMeasurer()
    private let menuLift = ChatMessageMenuLift()
    private var bubbleDisplayLink: CADisplayLink?
    /// The pane's width on screen when the current resize began, and the width it is moving to.
    private var resizingPaneWidths: (start: CGFloat, end: CGFloat) = (0, 0)
    private var composerTrailingConstraint: NSLayoutConstraint?
    private lazy var timestampPan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragTimestamps(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        return pan
    }()
    private var timestampReveal: CGFloat = 0
    private var timestampRevealAtDragStart: CGFloat = 0
    private var timestampReturn: UIViewPropertyAnimator?
    var onOpenMeetingPlace: (() -> Void)?
    var onScroll: (() -> Void)?

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll?()
    }

    private var timestampDragDirection: CGFloat {
        view.effectiveUserInterfaceLayoutDirection == .leftToRight ? -1 : 1
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === timestampPan, !messages.isEmpty,
              resizingScrollPosition == nil, !menuLift.isPresenting else { return false }
        let velocity = timestampPan.velocity(in: view)
        return velocity.x * timestampDragDirection > abs(velocity.y)
    }

    @objc private func dragTimestamps(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            timestampRevealAtDragStart = visibleMessageCells.first?.visibleTimestampReveal ?? timestampReveal
            timestampReturn?.stopAnimation(true)
            timestampReturn = nil
            fallthrough
        case .changed:
            let distance = pan.translation(in: view).x * timestampDragDirection
            setTimestampReveal(min(1, max(0, timestampRevealAtDragStart + distance / 60)))
        case .ended, .cancelled, .failed:
            guard timestampReveal > 0, !UIAccessibility.isReduceMotionEnabled else {
                setTimestampReveal(0)
                return
            }
            let animator = UIViewPropertyAnimator(duration: 0.22, curve: .easeOut) { [weak self] in
                self?.setTimestampReveal(0)
            }
            animator.addCompletion { [weak self] _ in self?.timestampReturn = nil }
            timestampReturn = animator
            animator.startAnimation()
        default:
            break
        }
    }

    private func setTimestampReveal(_ progress: CGFloat) {
        timestampReveal = progress
        for cell in visibleMessageCells {
            cell.revealTimestamp(progress)
        }
    }

    private func resetTimestampReveal() {
        guard isViewLoaded else { return }
        let isDragging = timestampPan.state == .began || timestampPan.state == .changed
        guard isDragging || timestampReveal > 0 || timestampReturn != nil else { return }
        if isDragging {
            timestampPan.isEnabled = false
            timestampPan.isEnabled = true
        }
        timestampReturn?.stopAnimation(true)
        timestampReturn = nil
        setTimestampReveal(0)
    }

    private(set) lazy var composer: ChatComposerView = {
        let composer = ChatComposerView()
        composer.onTextChanged = { [weak self] in self?.updateDraft() }
        composer.onLayout = { [weak self, weak composer] in
            guard let self, isViewLoaded else { return }
            if presentation == .split, conversationID == nil, let composer {
                updateComposerVisibility(composer)
            }
            updateMessageInsets()
        }
        composer.onSend = { [weak self] in self?.sendMessage() }
        updateComposerVisibility(composer)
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
        resetTimestampReveal()
        AppInstrumentation.shared.event("message.send")
        collectionView.layoutIfNeeded()
        let previousOffset = collectionView.contentOffset
        let previousHeight = collectionView.contentSize.height
        let readingHistory = previousOffset.y + collectionView.adjustedContentInset.top > 1
        let draftFrame = composer.convert(composer.bounds, to: view.window)
        composer.text = ""
        updateDraft()
        collectionView.stopScrollingAndZooming()
        if readingHistory {
            messages.append(message)
            collectionView.insertItems(at: [IndexPath(item: 0, section: 0)])
            view.window?.layoutIfNeeded()
            collectionView.layoutIfNeeded()
            collectionView.setContentOffset(
                CGPoint(x: previousOffset.x, y: previousOffset.y + collectionView.contentSize.height - previousHeight),
                animated: false
            )
            let animation = CASpringAnimation()
            let response = 0.5
            animation.mass = 1
            animation.stiffness = pow(2 * .pi / response, 2)
            animation.damping = 4 * .pi / response
            animation.duration = animation.settlingDuration
            collectionView._setContentOffset(
                CGPoint(x: previousOffset.x, y: -collectionView.adjustedContentInset.top),
                animated: true, animationCurve: 3, animationAdjustsForContentOffsetDelta: false, animation: animation
            )
            return
        }
        // Rotation can round the latest offset by a fraction of a point. UIKit
        // otherwise preserves a visible row instead of keeping the bottom pinned.
        collectionView.setContentOffset(
            CGPoint(x: previousOffset.x, y: -collectionView.adjustedContentInset.top), animated: false
        )
        let layout = collectionView.collectionViewLayout as! ChatMessageLayout
        layout.sendSourceFrame = draftFrame
        UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.collectionView.performBatchUpdates {
                self.messages.append(message)
                self.collectionView.insertItems(at: [IndexPath(item: 0, section: 0)])
            }
            self.view.window?.layoutIfNeeded()
        }
    }

    private lazy var messageCell = UICollectionView.CellRegistration<ChatMessageCell, ChatMessage> { [weak self] cell, _, message in
        guard let self else { return }
        configure(cell, for: message)
        cell.setTimestamp(message.sentAt, reveal: timestampReveal)
    }

    private func configure(_ cell: ChatMessageCell, for message: ChatMessage) {
        cell.representedMessageID = message.id
        cell.configure(
            text: message.text,
            isOutgoing: message.isOutgoing,
            action: message.opensMeetingPlace ? onOpenMeetingPlace : nil
        )
        cell.setMaximumBubbleWidth(maximumBubbleWidth)
        cell.setTrailingBubbleInset(trailingBubbleInset)
    }

    init(presentation: ChatPresentation, messageSession: ChatMessageSession) {
        self.presentation = presentation
        self.messageSession = messageSession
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
        for cell in visibleMessageCells {
            cell.setTrailingBubbleInset(inset)
        }
        collectionView.collectionViewLayout.invalidateLayout()
    }

    var trailingEdge: CGFloat { collectionView.bounds.width - trailingBubbleInset }

    /// Flow-layout cells adopt their final width immediately during a native inspector slide.
    /// Keep their outgoing contents on the pane's animated trailing edge instead.
    func animateTrailingEdge(from previous: CGFloat) {
        collectionView.layoutIfNeeded()
        guard let resize = view.layer.animation(forKey: "bounds.size") as? CABasicAnimation else { return }
        let delta = previous - trailingEdge
        for cell in visibleMessageCells {
            cell.animateTrailingEdge(by: delta, following: resize, in: view.layer)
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
        if menuLift.isPresenting {
            for cell in visibleMessageCells {
                cell.setMaximumBubbleWidth(limit)
            }
        } else {
            collectionView.reloadData()
        }
        collectionView.collectionViewLayout.invalidateLayout()
        applyScrollPosition(position)
    }

    func scrollPosition() -> ScrollPosition? {
        guard isViewLoaded, conversationID != nil, let scrollView = collectionView else { return nil }
        if let position = pendingScrollPosition ?? resizingScrollPosition { return position }
        // The flipped collection starts at the composer edge.
        let edge = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        if edge <= 1 { return .latest }
        // Past the end, UIKit is rubber-banding and the visible rows carry the position.
        if abs(scrollView.contentOffset.y - oldestOffset) <= 1 { return .oldest }
        let layout = scrollView.collectionViewLayout
        let rows = scrollView.indexPathsForVisibleItems.compactMap { layout.layoutAttributesForItem(at: $0) }
        guard let anchor = rows.filter({ $0.frame.maxY > edge }).min(by: { $0.frame.minY < $1.frame.minY }) else {
            return nil
        }
        return .message(id: message(at: anchor.indexPath).id, distance: anchor.frame.minY - edge)
    }

    /// The offset that shows the oldest message below the title.
    private var oldestOffset: CGFloat {
        let inset = collectionView.adjustedContentInset
        return max(-inset.top, collectionView.contentSize.height - collectionView.bounds.height + inset.bottom)
    }

    func preserveReadingPosition(during resize: () -> Void) {
        let position = scrollPosition()
        // UIKit chooses a visible row as its scroll target when the text wraps.
        // Pin the flipped list before it creates the inspector's offset animation.
        let layout = collectionView.collectionViewLayout as! ChatMessageLayout
        let previousPin = layout.pinnedEdge
        if case .latest? = position { layout.pinnedEdge = .latest }
        defer { layout.pinnedEdge = previousPin }

        resize()
        restoreScrollPosition(position)
        view.layoutIfNeeded()

        // UIKit adds a new width spring on each reversal while the earlier
        // springs keep running. Follow their sum, including on reloaded cells.
        let pane = view.layer
        for key in pane.animationKeys() ?? [] {
            guard let resize = pane.animation(forKey: key) as? CABasicAnimation,
                  resize.keyPath == "bounds.size", resize.isAdditive,
                  let start = resize.fromValue as? CGSize, start.width != 0 else { continue }
            for cell in visibleMessageCells {
                cell.animateTrailingEdge(by: start.width, following: resize, in: pane, key: key)
            }
        }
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
        let maximum = oldestOffset
        let target: CGFloat
        switch position {
        case .latest:
            target = minimum
        case .oldest:
            target = maximum
        case let .message(id, distance):
            guard let row = indexPath(forMessageWithID: id),
                  let frame = collectionView.layoutAttributesForItem(at: row)?.frame else { return }
            target = frame.minY - distance - inset.top
        }
        let offset = CGPoint(x: collectionView.contentOffset.x, y: min(maximum, max(minimum, target)))
        if abs(collectionView.contentOffset.y - offset.y) > 0.5 {
            collectionView.setContentOffset(offset, animated: false)
        }
    }

    /// Call before the animation that resizes the pane, so the swap to the resizing text is not animated.
    func beginBubbleResize() {
        resetTimestampReveal()
        resizingScrollPosition = scrollPosition()
        let layout = collectionView.collectionViewLayout as! ChatMessageLayout
        layout.resizeStartAttributes.removeAll()
        if case .oldest? = resizingScrollPosition {
            layout.pinnedEdge = .oldest
            layout.resizeStartAttributes = Dictionary(uniqueKeysWithValues: (0..<messages.count).compactMap { item in
                let row = IndexPath(item: item, section: 0)
                guard let attributes = layout.layoutAttributesForItem(at: row)?.copy() as? UICollectionViewLayoutAttributes else { return nil }
                if let cell = collectionView.cellForItem(at: row), let frame = cell.layer.presentation()?.frame {
                    attributes.frame = frame
                }
                return (row, attributes)
            })
        } else {
            layout.pinnedEdge = nil
        }
        resizingPaneWidths = (visiblePaneWidth, visiblePaneWidth)
        for cell in visibleMessageCells {
            cell.beginAnimatedText()
        }
        if bubbleDisplayLink == nil {
            let displayLink = CADisplayLink(target: self, selector: #selector(updateAnimatedBubbleText))
            displayLink.add(to: .main, forMode: .common)
            bubbleDisplayLink = displayLink
        }
    }

    /// Call inside the animation that resizes the pane. The rows take their heights for the new
    /// width in the same layout pass that moves them, so they travel with the pane.
    func resizeBubbles(toPaneWidth width: CGFloat) {
        resizingPaneWidths.end = width
        let limit = bubbleWidthLimit(for: width)
        guard limit > 0, limit != maximumBubbleWidth else { return }
        // A reversal returns to the position from before the first resize.
        resizingScrollPosition = scrollPosition()
        view.setNeedsLayout()
        maximumBubbleWidth = limit
        for cell in visibleMessageCells {
            cell.resizeBubble(toMaximumWidth: limit)
        }
        collectionView.collectionViewLayout.invalidateLayout()
    }

    @objc private func updateAnimatedBubbleText() {
        let (start, end) = resizingPaneWidths
        let progress = start == end ? 1 : min(1, max(0, (visiblePaneWidth - start) / (end - start)))
        let limit = bubbleWidthLimit(for: visiblePaneWidth)
        for cell in visibleMessageCells {
            cell.updateAnimatedText(progress: progress, widthLimit: limit)
        }
    }

    private var visiblePaneWidth: CGFloat {
        collectionView.layer.presentation()?.bounds.width ?? collectionView.bounds.width
    }

    func finishBubbleResize() {
        bubbleDisplayLink?.invalidate()
        bubbleDisplayLink = nil
        guard isViewLoaded else { return }
        (collectionView.collectionViewLayout as? ChatMessageLayout)?.pinnedEdge = nil
        (collectionView.collectionViewLayout as? ChatMessageLayout)?.resizeStartAttributes.removeAll()
        if let position = resizingScrollPosition {
            resizingScrollPosition = nil
            applyScrollPosition(position)
        }
        for cell in visibleMessageCells {
            cell.finishAnimatedText()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        resetTimestampReveal()
        finishBubbleResize()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        // Clip at the pane, leaving room beyond the safe-area edge for Send's spring.
        collectionView.clipsToBounds = false
        collectionView.transform = Self.verticalFlip
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.topEdgeEffect.isHidden = true
        collectionView.bottomEdgeEffect.isHidden = true
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .interactive
        collectionView.allowsSelection = false
        collectionView.addGestureRecognizer(timestampPan)
        collectionView.panGestureRecognizer.require(toFail: timestampPan)
        // The collection view's own menu offers no way to choose the menu's edge.
        collectionView.addInteraction(UIContextMenuInteraction(delegate: self))
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.collectionView.collectionViewLayout.invalidateLayout()
        }
        _ = messageCell
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateMessageInsets()
        if presentation == .compact {
            updatePaneWidth(view.safeAreaLayoutGuide.layoutFrame.width)
        }
        if let pendingScrollPosition {
            self.pendingScrollPosition = nil
            applyScrollPosition(pendingScrollPosition)
        } else if let resizingScrollPosition {
            applyScrollPosition(resizingScrollPosition)
        }
    }

    private func updateMessageInsets() {
        guard let host = collectionView.superview else { return }
        let viewport = collectionView.frame
        let safeFrame = host.safeAreaLayoutGuide.layoutFrame
        var titleBottom = navigationController.map { host.convert($0.navigationBar.bounds, from: $0.navigationBar).maxY }
            ?? safeFrame.minY
        if let title = navigationController?.topViewController?.navigationItem.titleView {
            // The section contributes another 16 pt between this inset and the first bubble.
            titleBottom = max(titleBottom, host.convert(title.bounds, from: title).maxY + 24)
        }
        let titleInset = max(0, max(titleBottom, safeFrame.minY) - viewport.minY)
        let composerFrame = host.convert(composer.bounds, from: composer)
        let composerOverlap = conversationID != nil && viewport.intersects(composerFrame)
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

    func prepareForPresentation() {
        // Finish the new cells' internal layout before the pane starts moving.
        // Otherwise their first layout inherits the sidebar's animation.
        view.layoutIfNeeded()
        collectionView.layoutIfNeeded()
        for cell in collectionView.visibleCells {
            cell.layoutIfNeeded()
        }
    }

    func showConversation(_ id: Conversation.ID?) {
        let conversation = id.flatMap { messageSession.conversation(withID: $0) }
        guard conversation?.id != conversationID else { return }
        resetTimestampReveal()
        conversationID = conversation?.id
        pendingScrollPosition = nil
        resizingScrollPosition = nil
        if isViewLoaded, let layout = collectionView.collectionViewLayout as? ChatMessageLayout {
            layout.pinnedEdge = nil
            layout.resizeStartAttributes.removeAll()
        }
        updateComposerVisibility(composer)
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

    var messageCount: Int { messages.count }

    private func updateComposerVisibility(_ composer: ChatComposerView) {
        let hasConversation = conversationID != nil
        if presentation == .split {
            // Lay out the glass below the window until a conversation is selected.
            // Translating the live view preserves the effect's rendering and avoids
            // UIKit's synchronous visibility update on the selection path.
            let height = max(composer.window?.bounds.height ?? 0, composer.superview?.bounds.height ?? 0)
            let transform: CGAffineTransform = hasConversation ? .identity : .init(translationX: 0, y: height)
            if composer.transform != transform {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                composer.transform = transform
                CATransaction.commit()
            }
            composer.isUserInteractionEnabled = hasConversation
            composer.accessibilityElementsHidden = !hasConversation
        } else {
            composer.isHidden = !hasConversation
        }
    }

    /// Scrolls so the message at `index`, counted from the oldest, sits just above the composer.
    func scrollForTesting(toMessageAt index: Int) {
        collectionView.layoutIfNeeded()
        guard let frame = collectionView.layoutAttributesForItem(at: indexPath(forMessageAt: index))?.frame else { return }
        let offset = frame.minY - collectionView.adjustedContentInset.top - 10
        collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: offset), animated: false)
    }

    func scrollToOldestForTesting() {
        collectionView.layoutIfNeeded()
        collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: oldestOffset), animated: false)
    }

    /// Visible bubbles keyed by their position from the oldest message, which stays stable across cell reuse.
    func visibleBubbles() -> [(id: String, view: UIView)] {
        visibleCells(prefix: "message.") { $0.bubbleView }
    }

    /// The visible bubbles' text, keyed like `visibleBubbles()`.
    func visibleBubbleTexts() -> [(id: String, view: UIView)] {
        visibleCells(prefix: "text.") { $0.textView }
    }

    private func messageElementID(for cell: ChatMessageCell) -> String? {
        guard let id = cell.representedMessageID, let index = messages.firstIndex(where: { $0.id == id }) else { return nil }
        return "message.\(index)"
    }

    override func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard AppInstrumentation.shared.isRecording, let cell = cell as? ChatMessageCell, let id = messageElementID(for: cell) else { return }
        AppInstrumentation.shared.event("message.display", input: ["element": id, "cell": String(describing: ObjectIdentifier(cell)), "phase": "begin"])
    }

    override func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard AppInstrumentation.shared.isRecording, let cell = cell as? ChatMessageCell, let id = messageElementID(for: cell) else { return }
        AppInstrumentation.shared.event("message.display", input: ["element": id, "cell": String(describing: ObjectIdentifier(cell)), "phase": "end"])
    }

    private func visibleCells(prefix: String, view: (ChatMessageCell) -> UIView) -> [(id: String, view: UIView)] {
        guard isViewLoaded else { return [] }
        return collectionView.visibleCells.compactMap { cell in
            guard let cell = cell as? ChatMessageCell, let id = messageElementID(for: cell) else { return nil }
            return (prefix + id.dropFirst("message.".count), view(cell))
        }
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        messages.count
    }

    private func message(at indexPath: IndexPath) -> ChatMessage {
        // Index zero is the latest message in the flipped collection.
        messages[messages.count - 1 - indexPath.item]
    }

    private func indexPath(forMessageAt index: Int) -> IndexPath {
        IndexPath(item: messages.count - 1 - index, section: 0)
    }

    private func indexPath(forMessageWithID id: ChatMessage.ID) -> IndexPath? {
        messages.firstIndex { $0.id == id }.map(indexPath(forMessageAt:))
    }

    private var visibleMessageCells: [ChatMessageCell] {
        collectionView.visibleCells.compactMap { $0 as? ChatMessageCell }
    }

    func collectionView(
        _ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        // Measure before scrolling so the flipped content extent stays fixed as cells appear.
        let width = max(1, collectionView.bounds.width - Self.horizontalInset)
        let item = message(at: indexPath)
        let input = ChatMessageMeasurer.Input(
            message: item.id, width: width, maximumBubbleWidth: maximumBubbleWidth,
            trailingInset: trailingBubbleInset,
            font: .preferredFont(forTextStyle: .body, compatibleWith: traitCollection),
            scale: traitCollection.displayScale, layoutDirection: traitCollection.layoutDirection
        )
        let measurement = measurer.size(
            for: input, text: item.text, hasAction: item.opensMeetingPlace && onOpenMeetingPlace != nil,
            traitCollection: traitCollection
        )
        if indexPath.item == 0, let layout = layout as? ChatMessageLayout, layout.sendSourceFrame != nil {
            layout.sendBubbleFrame = measurer.bubbleFrame(inRowOf: measurement, traitCollection: traitCollection) {
                configure($0, for: item)
            }
        }
        return measurement
    }

    #if ANIMATION_TESTING_DEFECTS
    func discardMeasurementsForTesting() {
        measurer.discardAll()
    }
    #endif

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = collectionView.indexPathForItem(at: location),
              let cell = collectionView.cellForItem(at: indexPath) as? ChatMessageCell,
              cell.bubbleFrame.contains(cell.contentView.convert(location, from: collectionView)) else { return nil }
        let message = message(at: indexPath)
        return UIContextMenuConfiguration(identifier: message.id as NSUUID, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = message.text
                },
                UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                    self?.deleteMessage(message.id)
                }
            ])
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        styleForMenuWith configuration: UIContextMenuConfiguration
    ) -> any ContextMenuStyle {
        // UIKit otherwise opens the menu above bubbles in the lower half of the screen.
        makeDefaultContextMenuStyle(menuAttachmentEdge: .bottom)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        menuLift.reset()
        guard let id = configuration.identifier as? UUID, let row = indexPath(forMessageWithID: id),
              let cell = collectionView.cellForItem(at: row) as? ChatMessageCell else { return nil }
        return menuLift.lift(cell, backgroundColor: liftedConversationBackground)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        menuLift.hideSource()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        menuLift.targetedPreview ?? bubblePreview(for: configuration)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        menuLift.end(animator: animator)
    }

    private func bubblePreview(for configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        // A deleted message has no bubble to return to.
        guard let id = configuration.identifier as? UUID, let row = indexPath(forMessageWithID: id),
              let cell = collectionView.cellForItem(at: row) as? ChatMessageCell else { return nil }
        let parameters = UIPreviewParameters()
        // The incoming fill is translucent. Back it so the lifted bubble does not pick up the dimmed
        // conversation. As in Messages, the elevated background lightens the bubble in dark appearance.
        parameters.backgroundColor = liftedConversationBackground
        parameters.visiblePath = UIBezierPath(
            roundedRect: cell.bubbleFrame, cornerRadius: cell.bubbleView.layer.cornerRadius
        )
        return UITargetedPreview(view: cell.contentView, parameters: parameters)
    }

    private func deleteMessage(_ id: ChatMessage.ID) {
        guard let conversationID, let index = messages.firstIndex(where: { $0.id == id }) else { return }
        let row = indexPath(forMessageAt: index)
        messageSession.deleteMessage(id, in: conversationID)
        collectionView.performBatchUpdates {
            messages.remove(at: index)
            collectionView.deleteItems(at: [row])
        }
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let message = message(at: indexPath)
        let cell = collectionView.dequeueConfiguredReusableCell(using: messageCell, for: indexPath, item: message)
        cell.contentView.transform = Self.verticalFlip
        return cell
    }
}

#Preview("Message") {
    let session = ChatMessageSession()
    let messages = ChatMessagesViewController(presentation: .compact, messageSession: session)
    let conversation = session.conversations[0]
    session.drafts[conversation.id] = "Message draft"
    messages.showConversation(conversation.id)
    let pane = ChatInputPane(content: messages, inputBar: messages.composer)
    pane.title = conversation.title
    messages.onOpenMeetingPlace = { [weak pane] in
        pane?.navigationController?.pushViewController(MeetingPlaceViewController(), animated: true)
    }
    return UINavigationController(rootViewController: pane)
}
