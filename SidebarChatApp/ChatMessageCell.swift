import AnimationTesting
import UIKit

final class ChatMessageCell: UICollectionViewCell {
    private static let textInset: CGFloat = 14
    /// Resizing text may take this much of the 28 pt side margins.
    private static let wrapAllowance: CGFloat = 16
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
    private var isResizing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubbleBackground.layer.cornerRadius = 16
        bubbleBackground.layer.cornerCurve = .continuous
        // The reflowing text can need more height than the bubble has reached.
        bubbleBackground.clipsToBounds = true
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
        resizeBubble(toMaximumWidth: width)
    }

    /// Changes the width limit while the resizing text stays in place.
    func resizeBubble(toMaximumWidth width: CGFloat) {
        maximumWidth.constant = width
        maximumWidth.isActive = width > 0
    }

    /// The label wraps for its final width at once. While the bubble animates to that size,
    /// a second label draws the text at the size currently on screen.
    func beginAnimatedText() {
        isResizing = true
        animatedLabel.font = messageLabel.font
        animatedLabel.text = messageLabel.text
        animatedLabel.textColor = messageLabel.textColor
        animatedLabel.isHidden = false
        messageLabel.alpha = 0
        updateAnimatedText()
    }

    func updateAnimatedText() {
        guard isResizing else { return }
        let visible = bubbleBackground.layer.presentation()?.bounds.size ?? bubbleBackground.bounds.size
        // A bubble that is nearly at its final width wraps as it will there, borrowing from its side
        // margins. Otherwise a line that only fits at the final width stays wrapped until the last
        // frame, while the bubble has already shrunk towards the height of the shorter text.
        let borrowed = min(Self.wrapAllowance, abs(bubbleBackground.bounds.width - visible.width))
        let width = visible.width - 2 * Self.textInset + borrowed
        let height = ceil(animatedLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        // Text that is briefly taller than its bubble keeps its last baseline and descenders inside.
        // The first line has spare room between its line box and the tops of its letters.
        let overflow = max(0, height - visible.height)
        animatedLabel.frame = CGRect(
            x: Self.textInset - borrowed / 2, y: overflow > 0 ? -overflow : (visible.height - height) / 2,
            width: width, height: height
        )
        let font = animatedLabel.font ?? messageLabel.font!
        if overflow > max(0, font.ascender - font.capHeight - 1) {
            AppInstrumentation.shared.event("message.text.clipped", input: ["by": "\(overflow)"])
        }
    }

    func finishAnimatedText() {
        guard isResizing else { return }
        isResizing = false
        animatedLabel.isHidden = true
        messageLabel.alpha = 1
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
