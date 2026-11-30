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
                HomeTabViewController()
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


private final class HomeTabViewController: UINavigationController, UITabBarController.Sidebar.Delegate {

    // Keep UIKit’s sidebar toggle in the leading navigation bar.
    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        tabBarController?.sidebar.isAvailable == true ? .disabled : .automatic
    }

    init() {
        super.init(nibName: nil, bundle: nil)
        setViewControllers([HomeViewController()], animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tabBarController?.sidebar.delegate = self
        setNeedsUpdateOfVerticalBarConfiguration()
    }

    func tabBarController(
        _ tabBarController: UITabBarController, sidebarAvailabilityDidChange sidebar: UITabBarController.Sidebar
    ) {
        setNeedsUpdateOfVerticalBarConfiguration()
    }
}

private final class HomeViewController: UICollectionViewController {
    private let itemCount = 100
    private let cellRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Int> { cell, _, number in
        var content = cell.defaultContentConfiguration()
        content.text = "項目 \(number)"
        cell.contentConfiguration = content
    }

    init() {
        let configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        navigationItem.style = .editor
        navigationItem.title = "ホーム"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.topEdgeEffect.style = .soft
        collectionView.backgroundColor = .systemBackground
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        itemCount
    }

    override func collectionView(
        _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: indexPath.item + 1)
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let navigationController, navigationController.topViewController === self else { return }

        let detail = UIViewController()
        detail.navigationItem.title = "項目 \(indexPath.item + 1)"
        detail.navigationItem.style = .editor
        detail.view.backgroundColor = .systemBackground
        navigationController.pushViewController(detail, animated: true)
    }
}
