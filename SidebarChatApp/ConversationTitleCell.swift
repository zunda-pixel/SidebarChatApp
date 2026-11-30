import UIKit

final class ConversationTitleCell: UICollectionViewListCell {
    lazy var trailingSeparatorConstraint = separatorLayoutGuide.trailingAnchor.constraint(equalTo: trailingAnchor)
    let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        automaticallyUpdatesBackgroundConfiguration = false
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

#Preview("Conversation Row", traits: .fixedLayout(width: 320, height: 53)) {
    let cell = ConversationTitleCell(frame: CGRect(x: 0, y: 0, width: 320, height: 53))
    cell.titleLabel.text = "Sample Chat 1"
    return cell
}
