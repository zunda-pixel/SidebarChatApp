import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let tabs = ConversationTabBarController()
        tabs.mode = .tabSidebar
        tabs.tabs = [
            UITab(title: "ホーム", image: UIImage(systemName: "house"), identifier: "home") { _ in
                let home = UIViewController()
                home.view.backgroundColor = .systemBackground

                let title = UILabel()
                title.text = "ホーム"
                title.font = .preferredFont(forTextStyle: .body)
                title.adjustsFontForContentSizeCategory = true
                title.translatesAutoresizingMaskIntoConstraints = false
                home.view.addSubview(title)
                let safeArea = home.view.safeAreaLayoutGuide
                NSLayoutConstraint.activate([
                    title.centerXAnchor.constraint(equalTo: safeArea.centerXAnchor),
                    title.centerYAnchor.constraint(equalTo: safeArea.centerYAnchor)
                ])
                return home
            },
            UITab(title: "チャット", image: UIImage(systemName: "bubble.left"), identifier: "chat") { _ in
                ChatSplitViewController()
            }
        ]
        tabs.sidebar.preferredLayout = .tile

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabs
        self.window = window
        window.makeKeyAndVisible()
    }
}

final class ConversationTabBarController: UITabBarController {
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let size = view.bounds.size
        let usesBottomTabBar = traitCollection.userInterfaceIdiom == .phone
            && size.width >= 600 && size.height > size.width
        let placement: UITabBarController.Sidebar.Placement = usesBottomTabBar ? .tabBar : .sidebar
        if sidebar.preferredPlacement != placement {
            sidebar.preferredPlacement = placement
            mode = usesBottomTabBar ? .tabBar : .tabSidebar
        }
    }
}
