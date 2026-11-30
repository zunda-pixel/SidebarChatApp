import UIKit
import UIKitCorePrivate

final class ConversationTabBarController: UITabBarController {
    private var dragHighWaterMark: CGFloat?

    func beginListDrag(_ scrollView: UIScrollView) {
        dragHighWaterMark = scrollView.contentOffset.y
    }

    func updateListDrag(_ scrollView: UIScrollView) {
        guard sidebar.preferredPlacement == .tabBar, scrollView.isDragging,
              let dragHighWaterMark else { return }
        let offset = scrollView.contentOffset.y
        if offset > dragHighWaterMark {
            self.dragHighWaterMark = offset
        } else if dragHighWaterMark - offset >= 16 {
            self.dragHighWaterMark = nil
            let selector = #selector(NSObject._observeScrollViewWillScroll(toTop:))
            let interaction = tabBar.interactions
                .compactMap { $0 as? NSObject }
                .first { $0.responds(to: selector) }
            // Restore the bar without scrolling the list to the top.
            _ = interaction?._observeScrollViewWillScroll(toTop: scrollView)
        }
    }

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
