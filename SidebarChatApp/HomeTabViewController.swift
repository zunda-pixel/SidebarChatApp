import UIKit

final class HomeTabViewController: UINavigationController, UITabBarController.Sidebar.Delegate {

    // Keep UIKit’s sidebar toggle in the leading navigation bar.
    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        tabBarController?.sidebar.isAvailable == true ? .disabled : .automatic
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tabBarController?.sidebar.delegate = self
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    func tabBarController(
        _ tabBarController: UITabBarController,
        sidebarAvailabilityDidChange sidebar: UITabBarController.Sidebar
    ) {
        setNeedsUpdateOfVerticalBarConfiguration()
    }
}
