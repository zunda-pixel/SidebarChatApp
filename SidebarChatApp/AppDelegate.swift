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
        tabs.sidebar.preferredPlacement = .sidebar
        tabs.sidebar.isHidden = true

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabs
        self.window = window
        window.makeKeyAndVisible()
    }
}
