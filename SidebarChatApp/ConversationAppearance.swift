import UIKit

let conversationPaneBackground = UIColor { traits in
    let baseTraits = UITraitCollection(traitsFrom: [
        traits,
        UITraitCollection(userInterfaceLevel: .base)
    ])
    return UIColor.systemBackground.resolvedColor(with: baseTraits)
}

/// The background behind content lifted by a context menu. As in Messages, it is lighter than the
/// pane in dark appearance and the same white in light appearance.
let liftedConversationBackground = UIColor { traits in
    let elevatedTraits = UITraitCollection(traitsFrom: [
        traits,
        UITraitCollection(userInterfaceLevel: .elevated)
    ])
    return UIColor.systemBackground.resolvedColor(with: elevatedTraits)
}
