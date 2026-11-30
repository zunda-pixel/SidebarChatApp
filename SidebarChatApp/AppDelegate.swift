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


private final class HomeTabViewController: UIViewController, UITabBarController.Sidebar.Delegate {
    private let content = HomeViewController()

    // Keep UIKit’s sidebar toggle in the leading navigation bar.
    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        tabBarController?.sidebar.isAvailable == true ? .disabled : .automatic
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        content.navigationItem.style = .editor
        content.navigationItem.title = "ホーム"
        let navigation = UINavigationController(rootViewController: content)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance

        addChild(navigation)
        navigation.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(navigation.view)
        NSLayoutConstraint.activate([
            navigation.view.topAnchor.constraint(equalTo: view.topAnchor),
            navigation.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navigation.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            navigation.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        navigation.didMove(toParent: self)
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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.topEdgeEffect.style = .soft
        collectionView.backgroundColor = .systemBackground
        collectionView.allowsSelection = false
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        itemCount
    }

    override func collectionView(
        _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: indexPath.item + 1)
    }
}
