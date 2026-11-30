import UIKit

final class ConversationTitleCell: UICollectionViewListCell {
    private static let selectionMargin: CGFloat = 20
    private static let titlePadding: CGFloat = 16
    lazy var trailingSeparatorConstraint = separatorLayoutGuide.trailingAnchor.constraint(equalTo: trailingAnchor)
    let titleLabel = UILabel()
    private let selectionBackground = UIView()
    private let selectionMark = UIImageView()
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
        contentView.addSubview(selectionBackground)
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)
        selectionMark.translatesAutoresizingMaskIntoConstraints = false
        selectionMark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20)
        selectionMark.isAccessibilityElement = false
        selectionMark.isHidden = true
        contentView.addSubview(selectionMark)
        NSLayoutConstraint.activate([
            selectionBackground.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            selectionBackground.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            selectionBackground.topAnchor.constraint(equalTo: contentView.topAnchor),
            selectionBackground.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            titleLeading,
            titleLabel.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor, constant: -Self.titlePadding),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            selectionMark.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor, constant: 12),
            selectionMark.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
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
        titleLeading.constant = showsCheckmark ? 44 : Self.titlePadding
        selectionMark.isHidden = !showsCheckmark
        selectionMark.image = showsCheckmark ? UIImage(systemName: selected ? "checkmark.circle.fill" : "circle") : nil
        selectionMark.tintColor = selected ? .white : .tertiaryLabel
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
