import UIKit

/// The split owns its geometry. This extension handles the divider's gestures and
/// follows UIKit's live width until the drag crosses a limit or interrupts a return.
extension ChatSplitViewController: UIGestureRecognizerDelegate {
    struct DividerInteraction {
        fileprivate static let hitSlop: CGFloat = 22
        fileprivate static let widthTolerance: CGFloat = 0.5
        fileprivate static let returnDuration: TimeInterval = 0.25

        fileprivate struct Drag {
            let startLocation: CGFloat
            var startWidth: CGFloat
            let usesNativeDivider: Bool
            var width: CGFloat?
        }

        fileprivate(set) var savedWidth = SavedListWidth()
        fileprivate var drag: Drag?
        fileprivate var returnAnimator: UIViewPropertyAnimator?
        fileprivate var isAdoptingNativeWidth = false
        fileprivate var appliedListResize = false
        var draggedWidth: CGFloat? { drag?.width }
    }

    func installDivider() {
        separator.backgroundColor = .opaqueSeparator
        separator.isUserInteractionEnabled = false
        separator.isHidden = true
        separator.translatesAutoresizingMaskIntoConstraints = false
        // UIKit reparents this column while presenting its inspector. Keep the divider
        // inside the column, outside the scrolling list, so its constraints stay attached.
        // Its trailing edge meets the detail. The list alone excludes the vertical
        // toolbar while closing; following that inset would separate the pane boundaries.
        listColumn.view.addSubview(separator)
        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalToConstant: 1),
            separator.trailingAnchor.constraint(equalTo: listColumn.view.trailingAnchor),
            separator.topAnchor.constraint(equalTo: listColumn.view.topAnchor),
            separator.bottomAnchor.constraint(equalTo: listColumn.view.bottomAnchor)
        ])
        // The grip straddles both panes, which clip their content, so each pane draws its half.
        dividerHandle.install(list: listColumn.view, detail: detailNavigation.view)
        // The divider appears and leaves in many places; the grip follows each change in the same
        // layout, including while the contact slides the list back in.
        separator.onVisibilityChange = { [weak self] in self?.updateDividerHandle() }
        let dividerPress = UILongPressGestureRecognizer(
            target: self,
            action: #selector(handleDividerDrag(_:))
        )
        dividerPress.delegate = self
        dividerPress.minimumPressDuration = 0
        split.view.addGestureRecognizer(dividerPress)
        let paneEdgePan = UIPanGestureRecognizer(
            target: self,
            action: #selector(handleDividerDrag(_:))
        )
        paneEdgePan.maximumNumberOfTouches = 1
        paneEdgePan.delegate = self
        split.view.addGestureRecognizer(paneEdgePan)
        listColumn.onLayout = { [weak self] in
            self?.adoptNativeListWidth()
            self?.updateDividerHandle()
        }
    }

    /// Applies the column limits when the divider starts or stops accepting drags.
    func updateListResizing() {
        if divider.appliedListResize != allowsListResize {
            updateColumnGeometry()
        } else {
            updateDividerHandle()
        }
    }

    func updateDivider(for layout: ChatColumnLayout) {
        divider.appliedListResize = layout.allowsListResize
        titleAligner.layoutDividerTitle(at: layout.listWidth)
        updateDividerHandle()
    }

    /// Adopts the list width UIKit sets while the person drags the divider, so the detail and its
    /// bubbles take the remaining width. Also adopts a width UIKit restored from an earlier launch.
    private func adoptNativeListWidth() {
        guard !divider.isAdoptingNativeWidth,
              divider.appliedListResize,
              allowsListResize,
              divider.draggedWidth == nil else { return }
        let layout = columnLayout
        guard !layout.keepsDividerWidth else { return }
        let width = split.primaryColumnWidth
        guard abs(width - layout.listWidth) >= DividerInteraction.widthTolerance,
              width >= ChatColumnLayout.minimumListWidth - DividerInteraction.widthTolerance,
              width <= layout.maximumListWidth + DividerInteraction.widthTolerance,
              layout.fullWidth > 0 else { return }
        divider.savedWidth.remember(width, fullWidth: layout.fullWidth)
        divider.isAdoptingNativeWidth = true
        updateColumnGeometry()
        divider.isAdoptingNativeWidth = false
    }

    /// The grip stays with the visible divider beside a conversation in split view, including
    /// while the panes slide to open or close the conversation or its contact, so it never vanishes
    /// from a moving divider. Beside the contact, the list and divider leave the screen. The tiled
    /// sidebar also changes this view's size; only a size change without moving panes, such as a
    /// rotation, removes the grip.
    private var showsDividerHandle: Bool {
        !separator.isHidden
            && separator.window != nil
            && !detailIsExpanded
            && hingePosition == nil
            && detailSizeTransition == nil
            && !selectionSummary.isTransitioning
            && (isMovingPanes || !isTransitioningSize)
    }

    private func updateDividerHandle() {
        let shown = showsDividerHandle
        if shown { dividerHandle.bringToFront() }
        dividerHandle.setShown(shown, animated: !isMovingPanes && !dividerHandle.isShown)
    }

    private var visibleListWidth: CGFloat {
        listColumn.view.layer.presentation()?.bounds.width ?? split.primaryColumnWidth
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        guard allowsListResize, let target = touch.view else { return false }
        let distance = abs(touch.location(in: split.view).x - visibleListWidth)
        guard distance <= DividerInteraction.hitSlop else { return false }
        let startsInPane = target.isDescendant(of: listColumn.view)
            || target.isDescendant(of: activeDetailView)
        return (gestureRecognizer is UIPanGestureRecognizer) == (startsInPane
            && divider.returnAnimator == nil)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: split.view)
        return abs(velocity.x) > abs(velocity.y)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer is UIPanGestureRecognizer && other is UIPanGestureRecognizer
            && other.view?.isDescendant(of: split.view) == true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        !(gestureRecognizer is UIPanGestureRecognizer) && !(other.view is UIScrollView)
    }

    @objc private func handleDividerDrag(_ gesture: UIGestureRecognizer) {
        guard allowsListResize else { return }
        let layout = columnLayout
        let location = gesture.location(in: split.view).x
        switch gesture.state {
        case .began:
            let interrupted = divider.returnAnimator != nil
            let width = interrupted ? visibleListWidth : split.primaryColumnWidth
            let pan = gesture as? UIPanGestureRecognizer
            let start = location - (pan?.translation(in: split.view).x ?? 0)
            divider.drag = .init(
                startLocation: start,
                startWidth: width,
                usesNativeDivider: !interrupted && pan == nil
            )
            if let animator = divider.returnAnimator {
                animator.pauseAnimation()
                return
            }
            guard pan != nil else { return }
            fallthrough
        case .changed:
            if divider.returnAnimator != nil {
                let width = visibleListWidth
                stopDividerReturn()
                divider.drag?.startWidth = width
            }
            guard let drag = divider.drag else { return }
            let width = drag.startWidth + location - drag.startLocation
            let limited = layout.limitedListWidth(width)
            if drag.usesNativeDivider,
               drag.width == nil,
               !layout.keepsDividerWidth,
               width == limited { return }
            divider.drag?.width = layout.resistedListWidth(width, startingAt: drag.startWidth)
            divider.savedWidth.remember(limited, fullWidth: layout.fullWidth)
            updateColumnGeometry()
        case .ended, .cancelled:
            divider.returnAnimator?.startAnimation()
            finishDividerDrag()
        default: break
        }
    }

    private func finishDividerDrag() {
        let drag = divider.drag
        divider.drag = nil
        guard let drag, let width = drag.width else { return }
        let beyondLimit = abs(width - columnLayout.listWidth) >= DividerInteraction.widthTolerance
        divider.savedWidth.isPinned = hasSelectionSummary || !drag.usesNativeDivider || !beyondLimit
        guard beyondLimit,
              !UIAccessibility.isReduceMotionEnabled,
              UIView.areAnimationsEnabled else {
            updateColumnGeometry()
            return
        }
        if !hasSelectionSummary, detailNavigation.topViewController === detail {
            startTitleAlignment(followingPane: true, handoff: .divider)
        }
        let resizingMessages = hasSelectionSummary ? nil : messages
        resizingMessages?.beginBubbleResize()
        let animator = UIViewPropertyAnimator(
            duration: DividerInteraction.returnDuration,
            controlPoint1: CGPoint(x: 1.0 / 3.0, y: 1),
            controlPoint2: CGPoint(x: 2.0 / 3.0, y: 1)
        )
        divider.returnAnimator = animator
        animator.addAnimations { [weak self] in
            guard let self else { return }
            resizingMessages?.resizeBubbles(toPaneWidth: columnLayout.splitDetailWidth)
            updateColumnGeometry()
            view.layoutIfNeeded()
        }
        animator.addCompletion { [weak self] _ in
            self?.divider.returnAnimator = nil
            resizingMessages?.finishBubbleResize()
        }
        animator.startAnimation()
    }

    func cancelDividerDrag() {
        divider.drag = nil
        stopDividerReturn()
    }

    func stopDividerReturn() {
        guard let animator = divider.returnAnimator else { return }
        animator.stopAnimation(true)
        divider.returnAnimator = nil
        messages.finishBubbleResize()
    }
}
