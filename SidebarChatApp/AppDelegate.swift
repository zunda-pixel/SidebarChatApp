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
    private let sidebarBar = UINavigationBar()
    private let content = HomeViewController()
    private lazy var navigationBarTop = sidebarBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)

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
        navigationItem.title = "ホーム"
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        sidebarBar.standardAppearance = appearance
        sidebarBar.setItems([navigationItem], animated: false)
        sidebarBar.translatesAutoresizingMaskIntoConstraints = false
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content.view)
        view.addSubview(sidebarBar)
        let scrollEdge = UIScrollEdgeElementContainerInteraction()
        scrollEdge.scrollView = content.collectionView
        scrollEdge.edge = .top
        sidebarBar.addInteraction(scrollEdge)
        NSLayoutConstraint.activate([
            content.view.topAnchor.constraint(equalTo: view.topAnchor),
            content.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            content.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            content.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sidebarBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            sidebarBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            navigationBarTop
        ])
        content.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tabBarController?.sidebar.delegate = self
        updateSidebarButton()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateSidebarButton()
        let topInset = max(0, sidebarBar.frame.maxY - view.safeAreaInsets.top)
        if content.additionalSafeAreaInsets.top != topInset {
            content.additionalSafeAreaInsets.top = topInset
        }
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
        // Match the editor navigation bar's top spacing in the sidebar layout.
        navigationBarTop.constant = sidebar.isAvailable ? 24 : 0
        if navigationItem.leadingItemGroups.first !== group {
            navigationItem.leadingItemGroups = group.map { [$0] } ?? []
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
