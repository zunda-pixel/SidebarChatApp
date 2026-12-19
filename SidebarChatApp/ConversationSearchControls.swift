import UIKit
import UIKitCorePrivate

/// The conversation list's native search field and its scope palette.
@MainActor
final class ConversationSearchControls {
    let controller = UISearchController(searchResultsController: nil)
    private let onScopeChange: (ConversationSearch.Scope) -> Void

    init(
        presentation: ChatPresentation,
        delegate: any UISearchBarDelegate & UISearchControllerDelegate,
        onScopeChange: @escaping (ConversationSearch.Scope) -> Void
    ) {
        self.onScopeChange = onScopeChange
        controller.obscuresBackgroundDuringPresentation = false
        // Below the title, the focused search bar takes the navigation bar's place as UIKit does by default.
        controller.hidesNavigationBarDuringPresentation = presentation == .stack
        controller.searchBar.delegate = delegate
        controller.delegate = delegate
        controller.searchBar.placeholder = "Search"
        controller.searchBar.searchTextField.accessibilityLabel = "Search Conversations"
    }

    func update(_ search: ConversationSearch) {
        if controller.searchBar.text != search.text {
            controller.searchBar.text = search.text
        }
        scopeControl.selectedSegmentIndex = search.scope.rawValue
    }

    func remove(from item: UINavigationItem) {
        // Removing the controller before changing integration keeps search out of the header.
        item._bottomPalette = nil
        item.searchController = nil
        item.searchBarPlacementAllowsToolbarIntegration = false
    }

    func setScopeVisible(_ visible: Bool, on item: UINavigationItem?) {
        item?._bottomPalette = visible ? scopePalette : nil
    }

    private lazy var scopeControl: UISegmentedControl = {
        let control = UISegmentedControl(items: ConversationSearch.Scope.allCases.map(\.title))
        control.accessibilityIdentifier = "Conversation Search Scope"
        control.selectedSegmentIndex = ConversationSearch().scope.rawValue
        control.addAction(
            UIAction { [weak self, weak control] _ in
                guard let self,
                      let index = control?.selectedSegmentIndex,
                      let scope = ConversationSearch.Scope(rawValue: index) else { return }
                onScopeChange(scope)
            },
            for: .valueChanged
        )
        return control
    }()

    private lazy var scopePalette: (UIView & NavigationBarPalette)? = {
        let content = UIView()
        let control = scopeControl
        let topInset: CGFloat = 4
        let bottomInset: CGFloat = 12
        let height = Double(topInset + 44 + bottomInset)
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0,
            leading: 20,
            bottom: 0,
            trailing: 20
        )
        content.insetsLayoutMarginsFromSafeArea = false
        let margins = content.layoutMarginsGuide
        let safeArea = content.safeAreaLayoutGuide
        control.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(control)
        let leading = control.leadingAnchor.constraint(equalTo: margins.leadingAnchor)
        let trailing = control.trailingAnchor.constraint(equalTo: margins.trailingAnchor)
        leading.priority = .defaultHigh
        trailing.priority = .defaultHigh
        NSLayoutConstraint.activate([
            leading,
            trailing,
            control.leadingAnchor.constraint(greaterThanOrEqualTo: safeArea.leadingAnchor),
            control.trailingAnchor.constraint(lessThanOrEqualTo: safeArea.trailingAnchor),
            control.topAnchor.constraint(equalTo: content.topAnchor, constant: topInset),
            control.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -bottomInset)
        ])
        let palette = makeNavigationBarPalette(contentView: content)
        palette?.preferredHeight = height
        palette?.minimumHeight = height
        palette?._displaysWhenSearchActive = true
        return palette
    }()
}
