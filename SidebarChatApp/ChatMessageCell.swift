import UIKit

final class ChatMessageCell: UICollectionViewCell {
    private static let textInset: CGFloat = 14
    private let bubble = UIView()
    private let bubbleBackground = UIView()
    private let messageLabel = UILabel()
    private let actionButton = UIButton(type: .custom)
    private var action: (() -> Void)?
    private lazy var actionHeight = bubble.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
    private lazy var animatedLabel: UILabel = {
        let label = UILabel()
        label.numberOfLines = 0
        label.isAccessibilityElement = false
        label.isHidden = true
        bubbleBackground.addSubview(label)
        return label
    }()
    private lazy var incomingAlignment = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor)
    private lazy var outgoingAlignment = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
    private lazy var maximumWidth = bubble.widthAnchor.constraint(lessThanOrEqualToConstant: 0)

    private lazy var backgroundLeading = bubbleBackground.leadingAnchor.constraint(equalTo: bubble.leadingAnchor)
    private lazy var backgroundTrailing = bubbleBackground.trailingAnchor.constraint(equalTo: bubble.trailingAnchor)
    private lazy var backgroundWidth = bubbleBackground.widthAnchor.constraint(equalToConstant: 0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubbleBackground.layer.cornerRadius = 16
        bubbleBackground.layer.cornerCurve = .continuous
        bubbleBackground.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bubbleBackground)
        bubble.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bubble)

        messageLabel.font = .preferredFont(forTextStyle: .body)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(messageLabel)

        let restingBackgroundWidth = bubbleBackground.widthAnchor.constraint(equalTo: bubble.widthAnchor)
        restingBackgroundWidth.priority = .defaultLow
        NSLayoutConstraint.activate([
            incomingAlignment,
            backgroundLeading,
            bubbleBackground.topAnchor.constraint(equalTo: bubble.topAnchor),
            bubbleBackground.bottomAnchor.constraint(equalTo: bubble.bottomAnchor),
            restingBackgroundWidth,
            bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor),
            bubble.topAnchor.constraint(equalTo: contentView.topAnchor),
            bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: Self.textInset),
            messageLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -Self.textInset),
            messageLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 9),
            messageLabel.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -9)
        ])

        actionButton.translatesAutoresizingMaskIntoConstraints = false
        actionButton.addAction(UIAction { [weak self] _ in self?.action?() }, for: .primaryActionTriggered)
        bubble.addSubview(actionButton)
        NSLayoutConstraint.activate([
            actionButton.leadingAnchor.constraint(equalTo: bubble.leadingAnchor),
            actionButton.trailingAnchor.constraint(equalTo: bubble.trailingAnchor),
            actionButton.topAnchor.constraint(equalTo: bubble.topAnchor),
            actionButton.bottomAnchor.constraint(equalTo: bubble.bottomAnchor)
        ])
    }

    var bubbleFrame: CGRect { bubble.frame }
    var bubbleView: UIView { bubbleBackground }

    func setTrailingBubbleInset(_ inset: CGFloat) {
        outgoingAlignment.constant = -inset
    }

    func updateSizingFont(compatibleWith traits: UITraitCollection) {
        messageLabel.font = .preferredFont(forTextStyle: .body, compatibleWith: traits)
    }

    func setMaximumBubbleWidth(_ width: CGFloat) {
        finishAnimatedText()
        maximumWidth.constant = width
        maximumWidth.isActive = width > 0
    }

    func setBackgroundWidthLimit(_ limit: CGFloat?) {
        guard let limit else {
            backgroundWidth.constant = bubble.bounds.width
            return
        }
        let textWidth = messageLabel.sizeThatFits(
            CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        ).width
        backgroundWidth.constant = min(limit, ceil(textWidth) + 2 * Self.textInset)
        backgroundWidth.isActive = true
    }

    var visibleBubbleWidth: CGFloat {
        bubbleBackground.layer.presentation()?.bounds.width ?? bubbleBackground.bounds.width
    }

    func prepareForNarrowing(from width: CGFloat) {
        guard width > bubble.bounds.width + 1 else { return }
        backgroundWidth.constant = width
        backgroundWidth.isActive = true
        showAnimatedText(bubbleWidth: width)
    }

    // Keep cell height stable while drawing text at the currently visible width.
    func updateAnimatedText() {
        guard backgroundWidth.isActive else { return }
        let width = visibleBubbleWidth
        guard !animatedLabel.isHidden || width > bubble.bounds.width + 1 else { return }
        showAnimatedText(bubbleWidth: width)
    }

    private func showAnimatedText(bubbleWidth: CGFloat) {
        let width = bubbleWidth - 2 * Self.textInset
        if animatedLabel.isHidden {
            animatedLabel.font = messageLabel.font
            animatedLabel.text = messageLabel.text
            animatedLabel.textColor = messageLabel.textColor
            animatedLabel.isHidden = false
            messageLabel.alpha = 0
        }
        animatedLabel.frame = CGRect(x: Self.textInset, y: messageLabel.frame.minY,
                                     width: width, height: messageLabel.bounds.height)
    }

    func finishAnimatedText() {
        if backgroundWidth.isActive {
            animatedLabel.isHidden = true
            messageLabel.alpha = 1
            backgroundWidth.isActive = false
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        updateBubbleColor()
    }

    private func updateBubbleColor() {
        bubbleBackground.backgroundColor = outgoingAlignment.isActive
            ? tintColor
            : .secondarySystemFill
    }

    func configure(text: String, isOutgoing: Bool, action: (() -> Void)?) {
        if outgoingAlignment.isActive != isOutgoing {
            (isOutgoing ? incomingAlignment : outgoingAlignment).isActive = false
            (isOutgoing ? backgroundLeading : backgroundTrailing).isActive = false
            (isOutgoing ? outgoingAlignment : incomingAlignment).isActive = true
            (isOutgoing ? backgroundTrailing : backgroundLeading).isActive = true
        }
        updateBubbleColor()
        self.action = action
        actionButton.isHidden = action == nil
        actionButton.accessibilityLabel = action == nil ? nil : text
        actionHeight.isActive = action != nil
        messageLabel.text = text
        messageLabel.textColor = isOutgoing ? .white : (action == nil ? .label : .link)
        messageLabel.isAccessibilityElement = action == nil
        messageLabel.accessibilityValue = isOutgoing ? "Sent" : "Received"
    }
}

#Preview("Outgoing Message Bubble", traits: .fixedLayout(width: 320, height: 56)) {
    let cell = ChatMessageCell(frame: CGRect(x: 0, y: 0, width: 320, height: 56))
    cell.setMaximumBubbleWidth(260)
    cell.setTrailingBubbleInset(20)
    cell.configure(text: "I'll be in touch.", isOutgoing: true, action: nil)
    return cell
}
