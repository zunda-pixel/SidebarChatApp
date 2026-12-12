import UIKit

private func conversationBackground(at level: UIUserInterfaceLevel) -> UIColor {
    UIColor { traits in
        UIColor.systemBackground.resolvedColor(
            with: traits.modifyingTraits { $0.userInterfaceLevel = level }
        )
    }
}

let conversationPaneBackground = conversationBackground(at: .base)

/// The background behind content lifted by a context menu. As in Messages, it is lighter than the
/// pane in dark appearance and the same white in light appearance.
let liftedConversationBackground = conversationBackground(at: .elevated)
