import UIKit

/// Measures message rows with a multiline label and reuses each measurement for the same
/// message, pane width, bubble constraints, font, display scale and layout direction.
@MainActor
final class ChatMessageMeasurer {
    struct Input: Hashable {
        let message: ChatMessage.ID
        let width: CGFloat
        let maximumBubbleWidth: CGFloat
        let trailingInset: CGFloat
        let font: UIFont
        let scale: CGFloat
        let layoutDirection: UITraitEnvironmentLayoutDirection
    }

    private let label = UILabel()
    private lazy var sizingCell = ChatMessageCell()
    private var measurements: [Input: CGSize] = [:]

    func size(
        for input: Input,
        text: String,
        hasAction: Bool,
        traitCollection: UITraitCollection
    ) -> CGSize {
        if let cached = measurements[input] {
            return cached
        }
        let measurement = AppInstrumentation.shared.measure(
            "message.size",
            input: [
                "message": input.message.uuidString,
                "width": "\(input.width)",
                "maximumBubbleWidth": "\(input.maximumBubbleWidth)",
                "trailingInset": "\(input.trailingInset)",
                "contentSize": traitCollection.preferredContentSizeCategory.rawValue,
                "font": input.font.fontName,
                "pointSize": "\(input.font.pointSize)",
                "scale": "\(input.scale)",
                "layoutDirection": "\(input.layoutDirection.rawValue)",
            ]
        ) {
            label.numberOfLines = 0
            label.font = input.font
            label.text = text
            let width = input.maximumBubbleWidth > 0 ? min(
                input.width,
                input.maximumBubbleWidth
            ) : input.width
            let textWidth = max(1, width - 2 * ChatMessageCell.textInset)
            let textHeight = label.sizeThatFits(CGSize(
                width: textWidth,
                height: .greatestFiniteMagnitude
            )).height
            let height = max(
                textHeight + 2 * ChatMessageCell.verticalInset,
                hasAction ? ChatMessageCell.minimumActionHeight : 0
            )
            return CGSize(width: input.width, height: ceil(height * input.scale) / input.scale)
        }
        measurements[input] = measurement
        return measurement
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
        measurements.removeAll()
    }
    #endif
}
