import UIKit

/// The grip drawn on the list/detail divider while the person can drag it.
///
/// UIKit's own column separator receives the drag and resizes the columns. Its line has no
/// thickness and no grip, so the app draws both. The grip ignores touches, which pass through to
/// the separator beneath it.
final class ConversationDividerHandle: UIView {
    static let size = CGSize(width: 6, height: 44)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .systemGray3
        layer.cornerRadius = Self.size.width / 2
        layer.cornerCurve = .continuous
        accessibilityElementsHidden = true
        alpha = 0
    }

    /// Centers the grip on the divider, given in the grip's superview coordinates.
    func center(on divider: CGRect) {
        let frame = CGRect(
            x: divider.midX - Self.size.width / 2, y: divider.midY - Self.size.height / 2,
            width: Self.size.width, height: Self.size.height
        )
        if self.frame != frame {
            self.frame = frame
        }
    }

    /// Fades the grip in once the panes settle and removes it when they start moving, so it never
    /// trails a pane in flight.
    func setShown(_ shown: Bool) {
        let alpha: CGFloat = shown ? 1 : 0
        guard self.alpha != alpha else { return }
        if shown {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                self.alpha = alpha
            }
        } else {
            layer.removeAllAnimations()
            self.alpha = alpha
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
