import UIKit

final class ConversationTitleCell: UICollectionViewListCell {
    private static let selectionMargin: CGFloat = 20
    private static let checkmarkBackgroundMargin: CGFloat = 18.5
    private static let titlePadding: CGFloat = 16
    private static let avatarSize: CGFloat = 44
    private static let avatarInset: CGFloat = 46
    private static let fullWidthAvatarInset: CGFloat = 26
    private static let selectionSlide: CGFloat = 32
    private static let verticalPadding: CGFloat = 14
    private static let selectionCornerRadius: CGFloat = 26
    private let titleLabel = UILabel()
    private let previewLabel = UILabel()
    private lazy var textStack = UIStackView(arrangedSubviews: [titleLabel, previewLabel])
    private let avatar = ConversationAvatarView(diameter: ConversationTitleCell.avatarSize)
    private let selectionBackground = UIView()
    private var usesCompactSelection = false
    private var fullWidthTrailingInset: CGFloat?
    private lazy var textTrailing = textStack.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -(Self.selectionMargin + Self.titlePadding)
    )
    private lazy var separatorTrailing = separatorLayoutGuide.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -(Self.selectionMargin + Self.titlePadding)
    )
    private lazy var selectionBackgroundLeading = selectionBackground.leadingAnchor.constraint(
        equalTo: leadingAnchor,
        constant: Self.selectionMargin
    )
    private lazy var avatarLeading = avatar.leadingAnchor.constraint(
        equalTo: leadingAnchor,
        constant: Self.avatarInset
    )

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureCheckmark()
        contentView.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0,
            leading: Self.selectionMargin,
            bottom: 0,
            trailing: Self.selectionMargin
        )
        selectionBackground.translatesAutoresizingMaskIntoConstraints = false
        selectionBackground.isHidden = true
        selectionBackground.isUserInteractionEnabled = false
        selectionBackground.backgroundColor = tintColor
        selectionBackground.layer.cornerCurve = .continuous
        insertSubview(selectionBackground, belowSubview: contentView)
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.lineBreakMode = .byTruncatingTail
        previewLabel.font = .preferredFont(forTextStyle: .subheadline)
        previewLabel.adjustsFontForContentSizeCategory = true
        previewLabel.numberOfLines = 2
        previewLabel.lineBreakMode = .byTruncatingTail
        previewLabel.textColor = .secondaryLabel
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        avatar.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(avatar)
        contentView.addSubview(textStack)
        NSLayoutConstraint.activate([
            selectionBackgroundLeading,
            selectionBackground.trailingAnchor.constraint(
                equalTo: trailingAnchor,
                constant: -Self.selectionMargin
            ),
            selectionBackground.topAnchor.constraint(equalTo: topAnchor),
            selectionBackground.bottomAnchor.constraint(equalTo: bottomAnchor),
            avatarLeading,
            avatar.topAnchor.constraint(
                equalTo: contentView.topAnchor,
                constant: Self.verticalPadding
            ),
            avatar.widthAnchor.constraint(equalToConstant: Self.avatarSize),
            avatar.heightAnchor.constraint(equalTo: avatar.widthAnchor),
            textStack.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            textTrailing,
            textStack.topAnchor.constraint(equalTo: avatar.topAnchor),
            separatorLayoutGuide.leadingAnchor.constraint(equalTo: textStack.leadingAnchor),
            separatorTrailing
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

    private func configureCheckmark() {
        accessories = [.multiselect(options: .init(
            reservedLayoutWidth: .custom(usesCompactSelection ? 20 : 40),
            backgroundColor: usesCompactSelection ? nil : .white
        ))]
    }

    func configure(name: String, preview: String) {
        titleLabel.text = name
        accessibilityLabel = name
        updatePreview(preview)
    }

    func updatePreview(_ preview: String) {
        previewLabel.text = preview
        accessibilityValue = preview
    }

    func setFullWidthMargins(trailingInset: CGFloat) {
        fullWidthTrailingInset = trailingInset
        avatarLeading.constant = Self.fullWidthAvatarInset + (configurationState.isEditing ? Self.selectionSlide : 0)
        textTrailing.constant = -trailingInset
        separatorTrailing.constant = -trailingInset
    }

    func setSeparatorExtendsToTrailingEdge(_ extends: Bool) {
        separatorTrailing.constant = fullWidthTrailingInset.map { -$0 }
            ?? (extends ? 0 : -(Self.selectionMargin + Self.titlePadding))
    }

    func applySelection(
        _ selected: Bool,
        showsCheckmark: Bool = false,
        compactInsets: NSDirectionalEdgeInsets? = nil,
        joinsPrevious: Bool = false,
        joinsNext: Bool = false
    ) {
        let compact = compactInsets != nil
        if usesCompactSelection != compact {
            usesCompactSelection = compact
            configureCheckmark()
            if !compact { backgroundConfiguration = .clear() }
        }
        let gray = selected && showsCheckmark && compact
        if let compactInsets {
            var background = UIBackgroundConfiguration.clear()
            background.backgroundInsets = compactInsets
            background.backgroundColor = gray ? .systemGray4 : .clear
            backgroundConfiguration = background
        }
        let tinted = selected && !gray
        selectionBackground.isHidden = !tinted
        if tinted {
            var corners: CACornerMask = []
            if !joinsPrevious { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
            if !joinsNext { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
            selectionBackground.layer.maskedCorners = corners
            selectionBackground.layer.cornerRadius = corners.isEmpty
                ? 0
                : Self.selectionCornerRadius
        }
        if selected {
            accessibilityTraits.insert(.selected)
        } else {
            accessibilityTraits.remove(.selected)
        }
        titleLabel.textColor = tinted ? .white : .label
        previewLabel.textColor = tinted ? UIColor.white.withAlphaComponent(0.88) : .secondaryLabel
        selectionBackgroundLeading.constant = showsCheckmark
            ? Self.checkmarkBackgroundMargin
            : Self.selectionMargin
        let browsingInset: CGFloat = fullWidthTrailingInset == nil
            ? Self.avatarInset
            : Self.fullWidthAvatarInset
        avatarLeading.constant = browsingInset + (showsCheckmark ? Self.selectionSlide : 0)
    }

    /// The outline of the single-selection background, in the cell's coordinates.
    var selectionOutline: UIBezierPath {
        UIBezierPath(
            roundedRect: bounds.insetBy(dx: Self.selectionMargin, dy: 0),
            cornerRadius: Self.selectionCornerRadius
        )
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let textHeight = titleLabel.font.lineHeight + textStack.spacing
            + CGFloat(previewLabel.numberOfLines) * previewLabel.font.lineHeight
        layoutAttributes.size.height = ceil(max(
            Self.avatarSize,
            textHeight
        ) + 2 * Self.verticalPadding)
        return layoutAttributes
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

#Preview("Selected Conversation Row", traits: .fixedLayout(width: 320, height: 86)) {
    let cell = ConversationTitleCell(frame: CGRect(x: 0, y: 0, width: 320, height: 86))
    cell.configure(name: "Alex Morgan", preview: "See you at two!")
    cell.applySelection(true)
    return cell
}
