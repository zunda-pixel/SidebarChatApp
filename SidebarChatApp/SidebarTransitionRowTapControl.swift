import UIKit

final class SidebarTransitionRowTapControl: UIControl {
    private weak var chat: ChatSplitViewController?
    private var trackedRow: IndexPath?
    private var touchOrigin = CGPoint.zero

    init(chat: ChatSplitViewController) {
        self.chat = chat
        super.init(frame: .zero)
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        conversationRow(at: point) != nil
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        touchOrigin = touch.location(in: self)
        trackedRow = conversationRow(at: touchOrigin)
        return trackedRow != nil
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let point = touch.location(in: self)
        return hypot(point.x - touchOrigin.x, point.y - touchOrigin.y) <= 10
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        defer { trackedRow = nil }
        guard let touch,
              let trackedRow,
              continueTracking(touch, with: event),
              conversationRow(at: touch.location(in: self)) == trackedRow else { return }
        chat?.list.handleRowTap(at: trackedRow)
    }

    private func conversationRow(at point: CGPoint) -> IndexPath? {
        guard let window else { return nil }
        return chat?.conversationRowDuringSidebarTransition(
            at: convert(point, to: window),
            in: window
        )
    }
}
