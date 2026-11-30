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

private struct HomeItem: Sendable, Hashable, Identifiable {
    let id = UUID()
    let label: String
}

private final class HomeViewController: UICollectionViewController {
    private enum Section {
        case items
    }

    private lazy var dataSource: UICollectionViewDiffableDataSource<Section, HomeItem> = {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, HomeItem> { cell, _, item in
            var content = cell.defaultContentConfiguration()
            content.text = item.label
            cell.contentConfiguration = content
        }
        return UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
    }()

    init() {
        let configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        navigationItem.title = "ホーム"
        let addButton = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
            self?.addItem()
        })
        addButton.accessibilityLabel = "項目を追加"
        navigationItem.rightBarButtonItem = addButton
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.topEdgeEffect.style = .soft
        collectionView.backgroundColor = .systemBackground

        var snapshot = NSDiffableDataSourceSnapshot<Section, HomeItem>()
        snapshot.appendSections([.items])
        snapshot.appendItems((1...20).map { HomeItem(label: "項目 \($0)") }, toSection: .items)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func addItem() {
        var snapshot = dataSource.snapshot()
        let item = HomeItem(label: "項目 \(snapshot.numberOfItems + 1)")
        snapshot.appendItems([item], toSection: .items)
        dataSource.apply(snapshot, animatingDifferences: true)
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let navigationController, navigationController.topViewController === self,
              let item = dataSource.itemIdentifier(for: indexPath) else { return }

        let detail = UIViewController()
        detail.navigationItem.title = item.label
        detail.view.backgroundColor = .systemBackground
        navigationController.pushViewController(detail, animated: true)
    }
}
