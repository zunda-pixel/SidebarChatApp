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
        content.navigationItem.style = .editor
        content.navigationItem.title = "ホーム"
        let navigation = UINavigationController(rootViewController: content)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance

        let split = UISplitViewController(style: .doubleColumn)
        split.preferredSplitBehavior = .tile
        split.preferredDisplayMode = .oneBesideSecondary
        split.preferredPrimaryColumnWidthFraction = 1
        split.maximumPrimaryColumnWidth = .greatestFiniteMagnitude
        split.minimumSecondaryColumnWidth = 0
        split.traitOverrides.horizontalSizeClass = .regular
        split.displayModeButtonVisibility = .never
        split.presentsWithGesture = false
        split.setViewController(navigation, for: .primary)

        addChild(split)
        split.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(split.view)
        NSLayoutConstraint.activate([
            split.view.topAnchor.constraint(equalTo: view.topAnchor),
            split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            split.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        split.didMove(toParent: self)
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
        if content.navigationItem.leadingItemGroups.first !== group {
            content.navigationItem.leadingItemGroups = group.map { [$0] } ?? []
        }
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
