import UIKit

/// The conversation's navigation title, shown as Messages does: a Liquid Glass capsule with the
/// contact's picture, name and a disclosure chevron that opens the contact details.
final class ConversationTitleButton: UIButton {
    static let avatarDiameter: CGFloat = 36
    private static let padding = NSDirectionalEdgeInsets(
        top: 6,
        leading: 6,
        bottom: 6,
        trailing: 14
    )
    private let avatar = ConversationAvatarView(diameter: ConversationTitleButton.avatarDiameter)
    private let nameLabel = UILabel()
    private let chevron = UIImageView()
    private lazy var content = UIStackView(arrangedSubviews: [avatar, nameLabel, chevron])

    var name: String {
        get { nameLabel.text ?? "" }
        set {
            nameLabel.text = newValue
            accessibilityLabel = newValue
            invalidateIntrinsicContentSize()
        }
    }

    /// Whether the contact details are open, so the next tap closes them.
    var showsContact = false {
        didSet {
            accessibilityHint = showsContact ? "Hides contact details" : "Shows contact details"
        }
    }

    init(name: String, primaryAction: UIAction) {
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.glass()
        configuration.cornerStyle = .capsule
        self.configuration = configuration
        addAction(primaryAction, for: .primaryActionTriggered)
        nameLabel.font = .preferredFont(forTextStyle: .headline)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textColor = .label
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chevron.image = UIImage(
            systemName: "chevron.forward",
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption1, scale: .small)
                .applying(UIImage.SymbolConfiguration(weight: .semibold))
        )
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        avatar.setContentCompressionResistancePriority(.required, for: .horizontal)
        content.axis = .horizontal
        content.alignment = .center
        content.spacing = 8
        content.setCustomSpacing(4, after: nameLabel)
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(
                equalTo: leadingAnchor,
                constant: Self.padding.leading
            ),
            content.trailingAnchor.constraint(
                equalTo: trailingAnchor,
                constant: -Self.padding.trailing
            ),
            content.topAnchor.constraint(
                equalTo: topAnchor,
                constant: Self.padding.top
            ),
            content.bottomAnchor.constraint(
                equalTo: bottomAnchor,
                constant: -Self.padding.bottom
            )
        ])
        isAccessibilityElement = true
        accessibilityTraits = [.button, .header]
        accessibilityHint = "Shows contact details"
        self.name = name
        registerForTraitChanges(
            [UITraitPreferredContentSizeCategory.self]
        ) { (button: ConversationTitleButton, _) in
            button.nameLabel.font = .preferredFont(
                forTextStyle: .headline,
                compatibleWith: button.traitCollection
            )
            button.invalidateIntrinsicContentSize()
            button.sizeToFit()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        let size = content.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return CGSize(
            width: size.width + Self.padding.leading + Self.padding.trailing,
            height: size.height + Self.padding.top + Self.padding.bottom
        )
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let fitting = intrinsicContentSize
        return CGSize(width: min(fitting.width, size.width), height: fitting.height)
    }
}

extension UINavigationItem {
    func configureConversationTitleAppearance() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        standardAppearance = appearance
        scrollEdgeAppearance = appearance
        compactAppearance = appearance
        compactScrollEdgeAppearance = appearance
    }

    /// Shows the conversation title as a glass capsule. The plain title stays set for the back
    /// button menu, state restoration and accessibility.
    func setConversationTitle(_ title: String?, onTitleTap: @escaping (String) -> Void) {
        if self.title != title {
            self.title = title
        }
        guard let title else {
            titleView = nil
            return
        }
        if let button = titleView as? ConversationTitleButton {
            guard button.name != title else { return }
            button.name = title
            button.sizeToFit()
            return
        }
        configureConversationTitleAppearance()
        let button = ConversationTitleButton(
            name: title,
            primaryAction: UIAction { [weak self] _ in
                guard let name = self?.title else { return }
                onTitleTap(name)
            }
        )
        button.sizeToFit()
        titleView = button
    }
}
