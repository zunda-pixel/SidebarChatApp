import UIKit

/// Measures message rows with an offscreen sizing cell and reuses each measurement for the same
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

    private lazy var sizingCell = ChatMessageCell()
    private var measurements: [Input: CGSize] = [:]

    /// The row size for `input`. `configure` sets up the sizing cell for the message.
    func size(
        for input: Input, traitCollection: UITraitCollection, configure: (ChatMessageCell) -> Void
    ) -> CGSize {
        if let cached = measurements[input] {
            return cached
        }
        let measurement = AppInstrumentation.shared.measure("message.size", input: [
            "message": input.message.uuidString,
            "width": "\(input.width)",
            "maximumBubbleWidth": "\(input.maximumBubbleWidth)",
            "trailingInset": "\(input.trailingInset)",
            "contentSize": traitCollection.preferredContentSizeCategory.rawValue,
            "font": input.font.fontName,
            "pointSize": "\(input.font.pointSize)",
            "scale": "\(input.scale)",
            "layoutDirection": "\(input.layoutDirection.rawValue)",
        ]) {
            prepareSizingCell(traitCollection: traitCollection, configure: configure)
            let size = sizingCell.contentView.systemLayoutSizeFitting(
                CGSize(width: input.width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            )
            return CGSize(width: input.width, height: ceil(size.height * input.scale) / input.scale)
        }
        measurements[input] = measurement
        return measurement
    }

    /// The bubble's frame in a row of `size`. A cache hit may leave the sizing cell configured for a
    /// different message, so this configures it again before laying it out.
    func bubbleFrame(
        inRowOf size: CGSize, traitCollection: UITraitCollection, configure: (ChatMessageCell) -> Void
    ) -> CGRect {
        prepareSizingCell(traitCollection: traitCollection, configure: configure)
        sizingCell.bounds = CGRect(origin: .zero, size: size)
        sizingCell.layoutIfNeeded()
        return sizingCell.bubbleFrame
    }

    private func prepareSizingCell(traitCollection: UITraitCollection, configure: (ChatMessageCell) -> Void) {
        traitCollection.performAsCurrent {
            sizingCell.updateSizingFont(compatibleWith: traitCollection)
            configure(sizingCell)
        }
    }

    #if ANIMATION_TESTING_DEFECTS
    func discardAll() {
        measurements.removeAll()
    }
    #endif
}
