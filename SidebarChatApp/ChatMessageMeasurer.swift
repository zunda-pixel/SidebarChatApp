import UIKit

/// Measures message rows with a multiline label and reuses each measurement for the same
/// message, pane width, bubble constraints, font, display scale and layout direction.
@MainActor
final class ChatMessageMeasurer {
    struct Layout: Equatable {
        let width: CGFloat
        let maximumBubbleWidth: CGFloat
        let trailingInset: CGFloat
        let font: UIFont
        let scale: CGFloat
        let layoutDirection: UITraitEnvironmentLayoutDirection
    }

    private let label = UILabel()
    private lazy var sizingCell = ChatMessageCell()
    private var measurements = MessageMeasurementCache<Layout>()

    func discard(_ message: ChatMessage.ID) {
        measurements.discard(message)
    }

    func discardDeletedMessages(in session: ChatMessageSession) {
        measurements.discardDeletedMessages(in: session)
    }

    func size(
        for message: ChatMessage,
        layout: Layout,
        hasAction: Bool,
        traitCollection: UITraitCollection
    ) -> CGSize {
        measurements.size(for: message.id, layout: layout) {
            AppInstrumentation.shared.measure(
                ChatEvent.messageSize.signpost,
                input: [
                    "message": message.id.uuidString,
                    "width": "\(layout.width)",
                    "maximumBubbleWidth": "\(layout.maximumBubbleWidth)",
                    "trailingInset": "\(layout.trailingInset)",
                    "contentSize": traitCollection.preferredContentSizeCategory.rawValue,
                    "font": layout.font.fontName,
                    "pointSize": "\(layout.font.pointSize)",
                    "scale": "\(layout.scale)",
                    "layoutDirection": "\(layout.layoutDirection.rawValue)",
                ]
            ) {
                label.numberOfLines = 0
                label.font = layout.font
                label.text = message.text
                let width = layout.maximumBubbleWidth > 0 ? min(
                    layout.width,
                    layout.maximumBubbleWidth
                ) : layout.width
                let textWidth = max(1, width - 2 * ChatMessageCell.textInset)
                let textHeight = label.sizeThatFits(CGSize(
                    width: textWidth,
                    height: .greatestFiniteMagnitude
                )).height
                let height = max(
                    textHeight + 2 * ChatMessageCell.verticalInset,
                    hasAction ? ChatMessageCell.minimumActionHeight : 0
                )
                return CGSize(width: layout.width, height: ceil(height * layout.scale) / layout.scale)
            }
        }
    }

    /// The bubble's frame in a row of `size`. A cache hit may leave the sizing cell configured for a
    /// different message, so this configures it again before laying it out.
    func bubbleFrame(
        inRowOf size: CGSize,
        traitCollection: UITraitCollection,
        configure: (ChatMessageCell) -> Void
    ) -> CGRect {
        traitCollection.performAsCurrent {
            sizingCell.updateSizingFont(compatibleWith: traitCollection)
            configure(sizingCell)
        }
        sizingCell.bounds = CGRect(origin: .zero, size: size)
        sizingCell.layoutIfNeeded()
        return sizingCell.bubbleFrame
    }

    #if ANIMATION_TESTING_DEFECTS
    func discardAll() {
        measurements = MessageMeasurementCache()
    }
    #endif
}
