import UIKit

final class ChatDetailViewController: UIViewController {
    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? {
        // The flipped message list's logical top is next to the composer.
        if edge == .top {
            return nil
        }
        return super.contentScrollView(for: edge)
    }
}
