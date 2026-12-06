import UIKit

@MainActor
final class ChatMessageMenuPreview {
    private let view: UIView
    private let content: UIView
    let targetedPreview: UITargetedPreview

    init?(from cell: ChatMessageCell, backgroundColor: UIColor) {
        guard let snapshot = cell.contentView.resizableSnapshotView(
            from: cell.bubbleFrame, afterScreenUpdates: false, withCapInsets: .zero
        ) else { return nil }
        let view = UIView(frame: snapshot.bounds)
        let content = UIView(frame: view.bounds)
        content.backgroundColor = backgroundColor
        snapshot.frame = content.bounds
        content.addSubview(snapshot)
        view.addSubview(content)
        let text = cell.textView
        let accessibleText = UIAccessibilityElement(accessibilityContainer: view)
        accessibleText.accessibilityLabel = (text as? UILabel)?.text
        accessibleText.accessibilityValue = text.accessibilityValue
        accessibleText.accessibilityTraits = .staticText
        accessibleText.accessibilityFrameInContainerSpace = text.convert(text.bounds, to: cell.contentView)
            .offsetBy(dx: -cell.bubbleFrame.minX, dy: -cell.bubbleFrame.minY)
        view.accessibilityElements = [accessibleText]
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(
            roundedRect: view.bounds, cornerRadius: cell.bubbleView.layer.cornerRadius
        )
        // Keep the source in a window so accessibility uses screen coordinates.
        cell.attachMenuPreview(view)
        self.view = view
        self.content = content
        targetedPreview = UITargetedPreview(view: view, parameters: parameters)
    }

    func matches(_ size: CGSize) -> Bool {
        abs(view.bounds.width - size.width) < 0.5 && abs(view.bounds.height - size.height) < 0.5
    }

    func fadeOut() {
        content.alpha = 0
    }

    func remove() {
        view.removeFromSuperview()
    }
}
