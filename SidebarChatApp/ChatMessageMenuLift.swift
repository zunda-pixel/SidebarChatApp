import UIKit

/// The message bubble lifted by an open context menu and the cropped preview drawn in its place.
/// The live bubble stays hidden while the preview is shown, so its text is drawn once.
@MainActor
final class ChatMessageMenuLift {
    private weak var sourceCell: ChatMessageCell?
    private var preview: ChatMessageMenuPreview?

    /// Whether a menu preview is on screen.
    var isPresenting: Bool { preview != nil }

    var targetedPreview: UITargetedPreview? { preview?.targetedPreview }

    /// Returns a previously lifted bubble to the conversation and discards its preview.
    func restoreSource() {
        sourceCell?.setMenuSourceHidden(false)
        sourceCell?.setMenuSourceAlpha(1)
        sourceCell = nil
        preview?.remove()
        preview = nil
    }

    /// Lifts `cell`'s bubble. The preview lies under the live text, so the bubble is hidden while
    /// UIKit scales the preview.
    func lift(_ cell: ChatMessageCell) -> UITargetedPreview? {
        guard let preview = ChatMessageMenuPreview(from: cell) else { return nil }
        sourceCell = cell
        hideSource()
        self.preview = preview
        return preview.targetedPreview
    }

    func hideSource() {
        sourceCell?.setMenuSourceHidden(true)
        sourceCell?.setMenuSourceAlpha(0)
    }

    /// Returns the bubble as the menu closes.
    func returnBubble(animator: (any UIContextMenuInteractionAnimating)?) {
        let preview = preview
        sourceCell?.setMenuSourceHidden(false)
        // Crossfade only when a hinge change rewrapped the bubble while the menu was open. Otherwise
        // the live text would appear under the returning preview, so swap them once it lands.
        let rewrapped = if let preview, let cell = sourceCell {
            !preview.matches(cell.bubbleFrame.size)
        } else {
            false
        }
        let animations = { [weak cell = sourceCell] in
            guard rewrapped else { return }
            cell?.setMenuSourceAlpha(1)
            preview?.fadeOut()
        }
        let completion = { [weak self] in
            guard let self, self.preview === preview else { return }
            restoreSource()
        }
        if let animator {
            animator.addAnimations(animations)
            animator.addCompletion(completion)
        } else {
            animations()
            completion()
        }
    }
}
