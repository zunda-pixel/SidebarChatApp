import UIKit

final class ChatDetailNavigationController: UINavigationController {
    func layoutTitle() {
        view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()
    }
}
