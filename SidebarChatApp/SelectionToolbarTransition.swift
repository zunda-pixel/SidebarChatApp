import UIKit

/// Draws the shared glass while a selection transition changes the toolbar's width.
/// UIKit supplies the interactive search and trash items at either end.
@MainActor
final class SelectionToolbarTransition {
    private let toolbar: UIToolbar
    private let glass: UIVisualEffectView
    private let searchContent: UIStackView
    private let searchLabel = UILabel()
    private let trash = UIImageView(image: UIImage(systemName: "trash"))
    private let diameter: CGFloat = 48

    init(toolbar: UIToolbar, container: UIView) {
        self.toolbar = toolbar
        let effect = UIGlassEffect(style: .regular)
        effect.isInteractive = true
        glass = UIVisualEffectView(effect: effect)
        glass.cornerConfiguration = .capsule()
        glass.accessibilityElementsHidden = true
        glass.isUserInteractionEnabled = false
        glass.contentView.clipsToBounds = true

        let magnifier = UIImageView(image: UIImage(systemName: "magnifyingglass"))
        magnifier.tintColor = .label
        searchLabel.font = .preferredFont(forTextStyle: .body)
        searchLabel.textColor = .secondaryLabel
        searchContent = UIStackView(arrangedSubviews: [magnifier, searchLabel])
        searchContent.alignment = .center
        searchContent.spacing = 8
        trash.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18)
        trash.contentMode = .center
        trash.tintColor = .tertiaryLabel
        for content in [searchContent, trash] {
            content.translatesAutoresizingMaskIntoConstraints = false
            glass.contentView.addSubview(content)
            content.centerYAnchor.constraint(
                equalTo: glass.contentView.centerYAnchor
            ).isActive = true
        }
        searchContent.leadingAnchor.constraint(
            equalTo: glass.contentView.leadingAnchor,
            constant: 14
        ).isActive = true
        trash.centerXAnchor.constraint(equalTo: glass.contentView.centerXAnchor).isActive = true
        container.addSubview(glass)
        toolbar.alpha = 0
    }

    func layout(
        in list: UIView,
        showingTrash: Bool,
        query: String,
        searchOffset: CGFloat,
        trashEnabled: Bool
    ) {
        guard let container = glass.superview else { return }
        let pane = list.convert(list.bounds, to: container)
        let width = showingTrash ? diameter : min(440, max(diameter, pane.width - 40))
        // The floating toolbar centers its controls 48 pt above the bottom of the list.
        let y = pane.maxY - 48 - diameter / 2
        let x: CGFloat
        if showingTrash {
            x = list.effectiveUserInterfaceLayoutDirection == .rightToLeft
                ? pane.minX + 10 : pane.maxX - 10 - width
        } else {
            x = pane.midX + searchOffset - width / 2
        }
        glass.frame = CGRect(x: x, y: y, width: width, height: diameter)
        searchLabel.text = query.isEmpty ? "Search" : query
        searchLabel.textColor = query.isEmpty ? .secondaryLabel : .label
        searchContent.alpha = showingTrash ? 0 : 1
        trash.tintColor = trashEnabled ? .label : .tertiaryLabel
        trash.alpha = showingTrash ? 1 : 0
        glass.layoutIfNeeded()
    }

    func finish() {
        glass.removeFromSuperview()
        toolbar.alpha = 1
    }
}
