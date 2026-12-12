import UIKit

/// The round contact picture shown in conversation rows, the conversation title and contact details.
final class ConversationAvatarView: UIView {
    private static let fill = UIColor(red: 0.15, green: 0.39, blue: 0.43, alpha: 1)
    private let icon = UIImageView()
    private let diameter: CGFloat

    init(diameter: CGFloat) {
        self.diameter = diameter
        super.init(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        backgroundColor = Self.fill
        layer.cornerRadius = diameter / 2
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        icon.image = UIImage(
            systemName: "person.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: diameter * 23 / 44)
        )
        icon.tintColor = .white
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: diameter, height: diameter)
    }
}
