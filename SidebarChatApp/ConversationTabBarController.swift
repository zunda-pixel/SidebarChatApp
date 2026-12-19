import UIKit
import UIKitCorePrivate

enum AppTab: String {
    case home, chat
}

final class ConversationTabBarController: UITabBarController {
    private var maximumDragOffsetY: CGFloat?
    private var rotatingPlacement: UITabBarController.Sidebar.Placement?

    func beginTrackingListDrag(_ scrollView: UIScrollView) {
        maximumDragOffsetY = scrollView.contentOffset.y
    }

    func updateTabBarForListDrag(_ scrollView: UIScrollView) {
        guard sidebar.preferredPlacement == .tabBar,
              scrollView.isDragging,
              let maximumDragOffsetY else { return }
        let offset = scrollView.contentOffset.y
        if offset > maximumDragOffsetY {
            self.maximumDragOffsetY = offset
        } else if maximumDragOffsetY - offset >= 16 {
            self.maximumDragOffsetY = nil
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
                identifier: AppTab.home.rawValue
            ) { _ in
                HomeTabViewController(rootViewController: HomeViewController())
            },
            UITab(
                title: "Chat",
                image: UIImage(systemName: "bubble.left"),
                identifier: AppTab.chat.rawValue
            ) { _ in
                ChatTabViewController()
            }
        ]
        tabs.setTabs(items, animated: false)
        tabs.sidebar.preferredLayout = .tile
        return tabs
    }

    private var incomingWidthClass: UIUserInterfaceSizeClass?

    private func placement(
        for size: CGSize,
        widthClass: UIUserInterfaceSizeClass
    ) -> UITabBarController.Sidebar.Placement {
        let usesSidebar = widthClass == .regular
            && (traitCollection.userInterfaceIdiom == .pad || size.width > size.height)
        return usesSidebar ? .sidebar : .tabBar
    }

    private func applyPlacement(_ placement: UITabBarController.Sidebar.Placement) {
        sidebar.preferredPlacement = placement
        // On iPad a closed sidebar otherwise collapses into the top tab strip.
        // Keep the system tab bar available in compact windows without a sidebar.
        if traitCollection.userInterfaceIdiom == .pad {
            setTabBarHidden(placement == .sidebar, animated: false)
        }
    }

    override func willTransition(
        to newCollection: UITraitCollection,
        with coordinator: any UIViewControllerTransitionCoordinator
    ) {
        incomingWidthClass = newCollection.horizontalSizeClass
        super.willTransition(to: newCollection, with: coordinator)
        let widthClass = newCollection.horizontalSizeClass
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            if self?.incomingWidthClass == widthClass { self?.incomingWidthClass = nil }
        }
    }

    override func viewWillTransition(
        to size: CGSize,
        with coordinator: any UIViewControllerTransitionCoordinator
    ) {
        super.viewWillTransition(to: size, with: coordinator)
        let widthClass = incomingWidthClass ?? traitCollection.horizontalSizeClass
        let target = placement(for: size, widthClass: widthClass)
        let chat = selectedViewController as? ChatTabViewController
        let applyChatTransition = chat?.prepareNavigationTransition(
            to: target == .tabBar ? .stack : .split,
            size: size
        )
        guard target != sidebar.preferredPlacement || applyChatTransition != nil else { return }
        rotatingPlacement = target
        let keepsSidebarClosed = chat?.hasConversationContent == true
        if target == .sidebar, keepsSidebarClosed { sidebar.isHidden = true }
        applyPlacement(target)
        applyChatTransition?()
        if !coordinator.animate(
            alongsideTransition: { [weak self] _ in
                if target == .sidebar, keepsSidebarClosed { self?.sidebar.isHidden = true }
            },
            completion: { [weak self] _ in
                guard let self, rotatingPlacement == target else { return }
                if target == .sidebar, keepsSidebarClosed { sidebar.isHidden = true }
                if applyChatTransition != nil { chat?.finishNavigationTransition() }
                rotatingPlacement = nil
                view.setNeedsLayout()
            }
        ) {
            if applyChatTransition != nil { chat?.finishNavigationTransition() }
            rotatingPlacement = nil
        }
    }

    // In portrait UIKit can present a modal sidebar even when the layout is .tile.
    // Keep the selected controller interactive beside it in regular iPad windows.
    private func updateSidebarPresentation(for placement: UITabBarController.Sidebar.Placement) {
        guard traitCollection.userInterfaceIdiom == .pad,
              let configuration = visualStyle(of: self)?.configuration,
              configuration.responds(to: #selector(getter: TabBarControllerAdaptiveConfiguration.supportsOverlaySidebarMode)),
              configuration.responds(to: #selector(setter: TabBarControllerAdaptiveConfiguration.supportsOverlaySidebarMode))
        else { return }
        let allowsOverlay = placement != .sidebar || view.bounds.width > view.bounds.height
        if configuration.supportsOverlaySidebarMode != allowsOverlay {
            configuration.supportsOverlaySidebarMode = allowsOverlay
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if incomingWidthClass == traitCollection.horizontalSizeClass { incomingWidthClass = nil }
        let placement = rotatingPlacement ?? placement(
            for: view.bounds.size,
            widthClass: traitCollection.horizontalSizeClass
        )
        updateSidebarPresentation(for: placement)
        if sidebar.preferredPlacement != placement {
            applyPlacement(placement)
            (selectedViewController as? ChatTabViewController)?.schedulePresentationUpdate()
        }
    }
}

#Preview("Home Tab") {
    ConversationTabBarController.makeDefault()
}
