import UIKit

let conversationPaneBackground = UIColor { traits in
    let baseTraits = UITraitCollection(traitsFrom: [
        traits,
        UITraitCollection(userInterfaceLevel: .base)
    ])
    return UIColor.systemBackground.resolvedColor(with: baseTraits)
}
