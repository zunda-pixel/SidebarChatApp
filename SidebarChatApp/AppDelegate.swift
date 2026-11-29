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

        let tabs = UITabBarController()
        tabs.mode = .tabSidebar
        tabs.tabs = [
            UITab(title: "チャット", image: UIImage(systemName: "bubble.left"), identifier: "chat") { _ in
                let navigation = UINavigationController(navigationBarClass: ChatNavigationBar.self, toolbarClass: nil)
                navigation.viewControllers = [ChatSplitViewController()]
                return navigation
            }
        ]
        tabs.sidebar.preferredLayout = .tile
        tabs.sidebar.preferredPlacement = .sidebar
        tabs.sidebar.isHidden = true

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabs
        self.window = window
        window.makeKeyAndVisible()
    }
}
