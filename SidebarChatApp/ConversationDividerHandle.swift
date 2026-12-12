import UIKit

/// The grip drawn on the list/detail divider while the person can drag it.
///
/// UIKit's own column separator receives the drag and resizes the columns. Its line has no
/// thickness and no grip, so the app draws both. The grip ignores touches, which pass through to
/// the separator beneath it.
///
/// Each pane clips its content, so the grip is drawn in two halves: one at the list column's
/// trailing edge and one at the detail pane's leading edge. Each half moves with its own pane, so
/// the grip stays on the divider through every pane animation without following it frame by frame.
@MainActor
final class ConversationDividerHandle {
    static let size = CGSize(width: 6, height: 44)
    /// The divider line's width. It ends at the list column's trailing edge, so the grip's center
    /// is half of it inside the list.
    static let dividerWidth: CGFloat = 1

    let listHalf: Half
    let detailHalf: Half

    init() {
        let center = Self.size.width / 2 + Self.dividerWidth / 2
        listHalf = Half(width: center, capsuleOffset: 0)
        detailHalf = Half(width: Self.size.width - center, capsuleOffset: -center)
    }

    /// Pins the halves to the list column's trailing edge and the detail pane's leading edge. The
    /// detail column reaches under the list, so its pane starts at the column's leading safe area.
    func install(list: UIView, detail: UIView) {
        for half in [listHalf, detailHalf] {
            half.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                half.widthAnchor.constraint(equalToConstant: half.width),
                half.heightAnchor.constraint(equalToConstant: Self.size.height)
            ])
        }
        list.addSubview(listHalf)
        listHalf.centerYAnchor.constraint(equalTo: list.centerYAnchor).isActive = true
        listHalf.trailingAnchor.constraint(equalTo: list.trailingAnchor).isActive = true
        attachDetailHalf(to: detail)
    }

    func attachDetailHalf(to detail: UIView) {
        guard detailHalf.superview !== detail else { return }
        detail.addSubview(detailHalf)
        detailHalf.centerYAnchor.constraint(equalTo: detail.centerYAnchor).isActive = true
        detailHalf.leadingAnchor.constraint(
            equalTo: detail.safeAreaLayoutGuide.leadingAnchor
        ).isActive = true
    }

    /// Keeps the detail half above views a navigation transition adds to the detail pane.
    func bringToFront() {
        for half in [listHalf, detailHalf] {
            if half.superview?.subviews.last !== half {
                half.superview?.bringSubviewToFront(half)
            }
        }
    }

    var isShown: Bool { listHalf.capsule.alpha > 0 }

    /// Shows the grip with the divider. It appears and leaves at once with a moving divider, and
    /// fades in when the divider becomes draggable in place, such as after closing the contact.
    func setShown(_ shown: Bool, animated: Bool) {
        let alpha: CGFloat = shown ? 1 : 0
        // Fade the capsules, not their clipping halves: UIKit skips layout animations for a
        // transparent view, which would leave a half at its destination while the panes move.
        let halves = [listHalf.capsule, detailHalf.capsule]
        guard halves.contains(where: { $0.alpha != alpha }) else { return }
        halves.forEach { $0.layer.removeAllAnimations() }
        if shown && animated {
            UIView.animate(
                withDuration: 0.2,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState]
            ) {
                halves.forEach { $0.alpha = alpha }
            }
        } else {
            // Appear and leave with the divider even inside a pane animation.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            halves.forEach { $0.alpha = alpha }
            CATransaction.commit()
        }
    }

    /// One side of the grip: the whole capsule, clipped to the part on its pane's side.
    final class Half: UIView {
        let width: CGFloat
        let capsule: UIView

        init(width: CGFloat, capsuleOffset: CGFloat) {
            self.width = width
            capsule = UIView(frame: CGRect(
                origin: CGPoint(x: capsuleOffset, y: 0),
                size: ConversationDividerHandle.size
            ))
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            clipsToBounds = true
            accessibilityElementsHidden = true
            capsule.alpha = 0
            capsule.backgroundColor = UIColor.label.withAlphaComponent(0.2)
            capsule.layer.cornerRadius = ConversationDividerHandle.size.width / 2
            capsule.layer.cornerCurve = .continuous
            addSubview(capsule)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }
}

/// The line between the list and the detail. It reports when it appears or leaves, including when
/// UIKit moves the list column out of and back into the window around the contact inspector, so
/// the grip can appear and leave with it.
final class ConversationDividerLine: UIView {
    var onVisibilityChange: (() -> Void)?

    override var isHidden: Bool {
        didSet {
            if isHidden != oldValue { onVisibilityChange?() }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onVisibilityChange?()
    }
}

/// The list column. It reports layout so the Chat split can follow the width UIKit gives the
/// column while the person drags the divider.
final class ChatListColumnViewController: UIViewController {
    var onLayout: (() -> Void)?

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        onLayout?()
    }
}
