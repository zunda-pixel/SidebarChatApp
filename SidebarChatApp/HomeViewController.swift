import UIKit

private struct HomeItem: Sendable, Identifiable {
    let id = UUID()
    let label: String
}

final class HomeViewController: UICollectionViewController {
    private enum Section {
        case items
    }

    private var items: [HomeItem.ID: HomeItem] = [:]
    private lazy var dataSource: UICollectionViewDiffableDataSource<Section, HomeItem.ID> = {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, HomeItem> { cell, _, item in
            var content = cell.defaultContentConfiguration()
            content.text = item.label
            cell.contentConfiguration = content
        }
        return UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] collectionView, indexPath, id in
            guard let item = self?.items[id] else { return nil }
            return collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
    }()

    init() {
        let configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        navigationItem.title = "Home"
        let addButton = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
            self?.addItem()
        })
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

        let initialItems = (1...20).map { HomeItem(label: "Item \($0)") }
        items = Dictionary(uniqueKeysWithValues: initialItems.map { ($0.id, $0) })
        var snapshot = NSDiffableDataSourceSnapshot<Section, HomeItem.ID>()
        snapshot.appendSections([.items])
        snapshot.appendItems(initialItems.map(\.id), toSection: .items)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        (tabBarController as? ConversationTabBarController)?.beginListDrag(scrollView)
    }

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        (tabBarController as? ConversationTabBarController)?.updateListDrag(scrollView)
    }

    private func addItem() {
        var snapshot = dataSource.snapshot()
        let item = HomeItem(label: "Item \(snapshot.numberOfItems + 1)")
        items[item.id] = item
        snapshot.appendItems([item.id], toSection: .items)
        dataSource.apply(snapshot, animatingDifferences: true)
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let navigationController, navigationController.topViewController === self,
              let id = dataSource.itemIdentifier(for: indexPath), let item = items[id] else { return }

        let detail = UIViewController()
        detail.view.backgroundColor = .systemBackground
        detail.navigationItem.title = item.label
        detail.preferredTransition = .zoom { [weak self] _ in
            guard let self, let row = dataSource.indexPath(for: id) else { return nil }
            return self.collectionView.cellForItem(at: row)
        }
        navigationController.pushViewController(detail, animated: true)
    }
}

#Preview("Home List") {
    HomeTabViewController()
}
