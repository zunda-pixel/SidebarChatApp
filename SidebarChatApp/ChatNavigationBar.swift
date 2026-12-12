import UIKit

/// The split's own navigation bars sit behind the outer bar's transparent background.
final class ChatNavigationBar: UINavigationBar {
    var passesThroughBackground = true

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard passesThroughBackground else { return hit }
        var ancestor = hit
        while let view = ancestor, view !== self {
            if view is UIControl { return hit }
            ancestor = view.superview
        }
        return nil
    }
}
