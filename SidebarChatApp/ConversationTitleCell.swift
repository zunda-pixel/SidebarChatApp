import UIKit

final class ConversationTitleCell: UICollectionViewListCell {
    private static let selectionMargin: CGFloat = 20
    private static let checkmarkBackgroundMargin: CGFloat = 18.5
    private static let titlePadding: CGFloat = 16
    lazy var trailingSeparatorConstraint = separatorLayoutGuide.trailingAnchor.constraint(equalTo: trailingAnchor)
    let titleLabel = UILabel()
    private let selectionBackground = UIView()
    private lazy var selectionBackgroundLeading = selectionBackground.leadingAnchor.constraint(
        equalTo: leadingAnchor, constant: Self.selectionMargin
    )
    private lazy var titleLeading = titleLabel.leadingAnchor.constraint(
        equalTo: contentView.layoutMarginsGuide.leadingAnchor, constant: Self.titlePadding
    )

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0, leading: Self.selectionMargin, bottom: 0, trailing: Self.selectionMargin
        )
        selectionBackground.translatesAutoresizingMaskIntoConstraints = false
        selectionBackground.isHidden = true
        selectionBackground.isUserInteractionEnabled = false
        selectionBackground.backgroundColor = tintColor
        selectionBackground.layer.cornerCurve = .continuous
        insertSubview(selectionBackground, belowSubview: contentView)
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            selectionBackgroundLeading,
            selectionBackground.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.selectionMargin),
            selectionBackground.topAnchor.constraint(equalTo: topAnchor),
            selectionBackground.bottomAnchor.constraint(equalTo: bottomAnchor),
            titleLeading,
            titleLabel.trailingAnchor.constraint(
                equalTo: contentView.layoutMarginsGuide.trailingAnchor,
                constant: -Self.titlePadding
            ),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        automaticallyUpdatesBackgroundConfiguration = false
        backgroundConfiguration = .clear()
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        selectionBackground.backgroundColor = tintColor
    }

    func applySelection(
        _ selected: Bool, showsCheckmark: Bool = false,
        joinsPrevious: Bool = false, joinsNext: Bool = false
    ) {
        selectionBackground.isHidden = !selected
        if selected {
            var corners: CACornerMask = []
            if !joinsPrevious { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
            if !joinsNext { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
            selectionBackground.layer.maskedCorners = corners
            selectionBackground.layer.cornerRadius = corners.isEmpty ? 0 : 18
            accessibilityTraits.insert(.selected)
        } else {
            accessibilityTraits.remove(.selected)
        }
        titleLabel.textColor = selected ? .white : .label
        selectionBackgroundLeading.constant = showsCheckmark ? Self.checkmarkBackgroundMargin : Self.selectionMargin
        titleLeading.constant = showsCheckmark ? -16 : Self.titlePadding
        if showsCheckmark != !accessories.isEmpty {
            accessories = showsCheckmark ? [.multiselect(options: .init(reservedLayoutWidth: .custom(40), backgroundColor: .white))] : []
        }
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        layoutAttributes.size.height = ceil(UIFontMetrics(forTextStyle: .body).scaledValue(
            for: 53, compatibleWith: traitCollection
        ))
        return layoutAttributes
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

#Preview("Selected Conversation Row", traits: .fixedLayout(width: 320, height: 53)) {
    let cell = ConversationTitleCell(frame: CGRect(x: 0, y: 0, width: 320, height: 53))
    cell.titleLabel.text = "Sample Chat 1"
    cell.applySelection(true)
    return cell
}
