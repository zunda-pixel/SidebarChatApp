import UIKit

final class HomeViewController: UICollectionViewController {
    private lazy var dataSource: UICollectionViewDiffableDataSource<Int, String> = {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, String> {
            cell, _, item in
            var content = cell.defaultContentConfiguration()
            content.text = item
            cell.contentConfiguration = content
        }
        return UICollectionViewDiffableDataSource(collectionView: collectionView) {
            collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(
                using: registration,
                for: indexPath,
                item: item
            )
        }
    }()

    init() {
        let configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        super.init(
            collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration)
        )
        navigationItem.title = "Home"
        let addButton = UIBarButtonItem(
            systemItem: .add,
            primaryAction: UIAction { [weak self] _ in
                self?.addItem()
            }
        )
        addButton.accessibilityLabel = "Add Item"
        navigationItem.setRightBarButton(addButton, animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.topEdgeEffect.style = .soft

        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems((1...20).map { "Item \($0)" })
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        (tabBarController as? ConversationTabBarController)?.beginTrackingListDrag(scrollView)
    }

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        (tabBarController as? ConversationTabBarController)?.updateTabBarForListDrag(scrollView)
    }

    private func addItem() {
        var snapshot = dataSource.snapshot()
        snapshot.appendItems(["Item \(snapshot.numberOfItems + 1)"])
        dataSource.apply(snapshot, animatingDifferences: true)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        didSelectItemAt indexPath: IndexPath
    ) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let navigationController,
              navigationController.topViewController === self,
              let item = dataSource.itemIdentifier(for: indexPath) else { return }

        let detail = UIViewController()
        detail.view.backgroundColor = .systemBackground
        detail.navigationItem.title = item
        detail.preferredTransition = .zoom { [weak self] _ in
            guard let self, let row = dataSource.indexPath(for: item) else { return nil }
            return self.collectionView.cellForItem(at: row)
        }
        navigationController.pushViewController(detail, animated: true)
    }
}

#Preview("Home List") {
    HomeTabViewController(rootViewController: HomeViewController())
}
