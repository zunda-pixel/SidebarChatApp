import UIKit
import UIKitCorePrivate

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
                HomeViewController()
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


private final class HomeViewController: UIViewController, UITabBarController.Sidebar.Delegate {
    private let sidebarBar = UINavigationBar()

    private lazy var sidebarButtonGroup: UIBarButtonItemGroup = {
        let item = tabBarController.flatMap(sidebarToggleBarButtonItemGroup(for:))?.barButtonItems.first
        let button = UIBarButtonItem(
            image: item?.image ?? UIImage(systemName: "sidebar.left"),
            primaryAction: UIAction { [weak self] _ in
                guard let sidebar = self?.tabBarController?.sidebar, sidebar.isAvailable else { return }
                sidebar.preferredLayout = .tile
                sidebar.isHidden = false
            }
        )
        button.accessibilityLabel = item?.accessibilityLabel ?? "Toggle sidebar"
        return UIBarButtonItemGroup(barButtonItems: [button], representativeItem: nil)
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.style = .editor
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        sidebarBar.standardAppearance = appearance
        sidebarBar.setItems([navigationItem], animated: false)
        sidebarBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(sidebarBar)
        NSLayoutConstraint.activate([
            sidebarBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            sidebarBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            sidebarBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        ])

        let title = UILabel()
        title.text = "ホーム"
        title.font = .preferredFont(forTextStyle: .body)
        title.adjustsFontForContentSizeCategory = true
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)
        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            title.centerXAnchor.constraint(equalTo: safeArea.centerXAnchor),
            title.centerYAnchor.constraint(equalTo: safeArea.centerYAnchor)
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tabBarController?.sidebar.delegate = self
        updateSidebarButton()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateSidebarButton()
    }

    func tabBarController(
        _ tabBarController: UITabBarController,
        sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar,
        animator: any UITabBarController.Sidebar.Animating
    ) {
        animator.addAnimations { [weak self] in self?.updateSidebarButton() }
    }

    func tabBarController(
        _ tabBarController: UITabBarController, sidebarAvailabilityDidChange sidebar: UITabBarController.Sidebar
    ) {
        updateSidebarButton()
    }

    private func updateSidebarButton() {
        guard let sidebar = tabBarController?.sidebar else { return }
        let group = sidebar.isAvailable && sidebar.isHidden ? sidebarButtonGroup : nil
        sidebarBar.isHidden = group == nil
        if navigationItem.leadingItemGroups.first !== group {
            navigationItem.leadingItemGroups = group.map { [$0] } ?? []
        }
    }
}
