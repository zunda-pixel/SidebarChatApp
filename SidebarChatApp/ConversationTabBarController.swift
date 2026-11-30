import UIKit

final class ConversationTabBarController: UITabBarController {
    static func makeDefault() -> ConversationTabBarController {
        let tabs = ConversationTabBarController()
        tabs.mode = .tabSidebar
        tabs.tabBarMinimizeBehavior = .onScrollDown
        tabs.tabs = [
            UITab(
                title: "Home",
                image: UIImage(systemName: "house"),
                identifier: "home"
            ) { _ in
                HomeTabViewController()
            },
            UITab(
                title: "Chat",
                image: UIImage(systemName: "bubble.left"),
                identifier: "chat"
            ) { _ in
                ChatTabViewController()
            }
        ]
        tabs.sidebar.preferredLayout = .tile
        return tabs
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let size = view.bounds.size
        let usesSidebar = traitCollection.horizontalSizeClass == .regular
            && (traitCollection.userInterfaceIdiom == .pad || size.width > size.height)
        let placement: UITabBarController.Sidebar.Placement = usesSidebar ? .sidebar : .tabBar
        if sidebar.preferredPlacement != placement {
            sidebar.preferredPlacement = placement
            (selectedViewController as? ChatTabViewController)?.requestTabPlacementUpdate()
        }
    }
}

#Preview("Home Tab") {
    ConversationTabBarController.makeDefault()
}
