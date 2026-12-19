import UIKit

/// Reveals timestamps during a horizontal drag and returns the bubbles on release.
@MainActor
final class ChatMessageTimestamps: NSObject, UIGestureRecognizerDelegate {
    private static let revealDistance: CGFloat = 60
    private static let returnDuration: TimeInterval = 0.22

    private let canBegin: () -> Bool
    private let visibleCells: () -> [ChatMessageCell]
    // Measure drags in the pane's coordinates even when the collection is flipped.
    private weak var coordinateView: UIView?
    private lazy var pan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleTimestampPan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        return pan
    }()

    private enum Interaction {
        case idle
        case dragging(from: CGFloat)
        case returning(UIViewPropertyAnimator)
    }

    private var interaction = Interaction.idle
    private(set) var progress: CGFloat = 0 {
        didSet {
            for cell in visibleCells() { cell.revealTimestamp(progress) }
        }
    }

    init(canBegin: @escaping () -> Bool, visibleCells: @escaping () -> [ChatMessageCell]) {
        self.canBegin = canBegin
        self.visibleCells = visibleCells
    }

    func install(in collectionView: UICollectionView, relativeTo view: UIView) {
        coordinateView = view
        collectionView.addGestureRecognizer(pan)
        collectionView.panGestureRecognizer.require(toFail: pan)
    }

    private var dragDirection: CGFloat {
        coordinateView?.effectiveUserInterfaceLayoutDirection == .leftToRight ? -1 : 1
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, canBegin() else { return false }
        let velocity = pan.velocity(in: coordinateView)
        return velocity.x * dragDirection > abs(velocity.y)
    }

    @objc private func handleTimestampPan(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            let start = visibleCells().first?.visibleTimestampReveal ?? progress
            interruptReturnAnimation()
            interaction = .dragging(from: start)
            fallthrough
        case .changed:
            guard case let .dragging(start) = interaction else { return }
            let distance = pan.translation(in: coordinateView).x * dragDirection
            progress = min(1, max(0, start + distance / Self.revealDistance))
        case .ended, .cancelled, .failed:
            guard progress > 0, !UIAccessibility.isReduceMotionEnabled else {
                interaction = .idle
                progress = 0
                return
            }
            let animator = UIViewPropertyAnimator(
                duration: Self.returnDuration,
                curve: .easeOut
            ) { [weak self] in
                self?.progress = 0
            }
            animator.addCompletion { [weak self] _ in self?.interaction = .idle }
            interaction = .returning(animator)
            animator.startAnimation()
        default:
            break
        }
    }

    private func interruptReturnAnimation() {
        if case let .returning(animator) = interaction {
            animator.stopAnimation(true)
        }
    }

    func reset() {
        if case .idle = interaction { return }
        if case .dragging = interaction {
            pan.isEnabled = false
            pan.isEnabled = true
        }
        interruptReturnAnimation()
        interaction = .idle
        progress = 0
    }
}
