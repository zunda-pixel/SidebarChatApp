import UIKit
import UIKitCorePrivate

final class ConversationTabBarController: UITabBarController {
    private var dragHighWaterMark: CGFloat?
    private var rotatingChatPlacement: UITabBarController.Sidebar.Placement?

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
        let items = [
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
        tabs.setTabs(items, animated: false)
        tabs.sidebar.preferredLayout = .tile
        return tabs
    }

    private func placement(for size: CGSize) -> UITabBarController.Sidebar.Placement {
        let usesSidebar = traitCollection.horizontalSizeClass == .regular
            && (traitCollection.userInterfaceIdiom == .pad || size.width > size.height)
        return usesSidebar ? .sidebar : .tabBar
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        let target = placement(for: size)
        guard target != sidebar.preferredPlacement,
              let chat = selectedViewController as? ChatTabViewController,
              let updateChat = chat.prepareDetailRotation(to: target, size: size) else { return }
        // Prepare the new stack before UIKit starts animating its bounds.
        rotatingChatPlacement = target
        sidebar.preferredPlacement = target
        updateChat()
        if !coordinator.animate(alongsideTransition: { [weak self] _ in
            if target == .sidebar { self?.sidebar.isHidden = true }
        }, completion: { [weak self] _ in
            guard let self, rotatingChatPlacement == target else { return }
            if target == .sidebar { sidebar.isHidden = true }
            chat.finishDetailRotation()
            rotatingChatPlacement = nil
            view.setNeedsLayout()
        }) {
            chat.finishDetailRotation()
            rotatingChatPlacement = nil
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let placement = rotatingChatPlacement ?? placement(for: view.bounds.size)
        if sidebar.preferredPlacement != placement {
            sidebar.preferredPlacement = placement
            (selectedViewController as? ChatTabViewController)?.requestTabPlacementUpdate()
        }
    }
}

#Preview("Home Tab") {
    ConversationTabBarController.makeDefault()
}
