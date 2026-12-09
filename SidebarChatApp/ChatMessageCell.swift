import AnimationTesting
import UIKit

final class ChatMessageCell: UICollectionViewCell {
    private static let textInset: CGFloat = 14
    private let bubble = UIView()
    /// A zero-width view on the bubble's fixed side: leading for incoming, trailing for outgoing.
    /// It holds the background, so a width set while the cell is resizing grows from that side
    /// without following the cell's animated width a frame late.
    private let bubbleEdge = UIView()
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

    private lazy var incomingEdge = bubbleEdge.leadingAnchor.constraint(equalTo: bubble.leadingAnchor)
    private lazy var outgoingEdge = bubbleEdge.leadingAnchor.constraint(equalTo: bubble.trailingAnchor)
    private lazy var backgroundLeading = bubbleBackground.leadingAnchor.constraint(equalTo: bubble.leadingAnchor)
    private lazy var backgroundTrailing = bubbleBackground.trailingAnchor.constraint(equalTo: bubble.trailingAnchor)
    private var backgroundConstraints: [NSLayoutConstraint] = []
    private var resizingConstraints: [NSLayoutConstraint] = []
    private var resizeStart = CGSize.zero
    private var isResizing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubbleBackground.layer.cornerRadius = 16
        bubbleBackground.layer.cornerCurve = .continuous
        // The reflowing text can need more height than the bubble has reached.
        bubbleBackground.clipsToBounds = true
        bubbleBackground.translatesAutoresizingMaskIntoConstraints = false
        bubbleEdge.translatesAutoresizingMaskIntoConstraints = false
        bubbleEdge.isUserInteractionEnabled = false
        contentView.addSubview(bubbleEdge)
        bubbleEdge.addSubview(bubbleBackground)
        bubble.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bubble)

        messageLabel.font = .preferredFont(forTextStyle: .body)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(messageLabel)

        let restingBackgroundWidth = bubbleBackground.widthAnchor.constraint(equalTo: bubble.widthAnchor)
        restingBackgroundWidth.priority = .defaultLow
        backgroundConstraints = [
            backgroundLeading,
            backgroundTrailing,
            bubbleBackground.topAnchor.constraint(equalTo: bubble.topAnchor),
            bubbleBackground.bottomAnchor.constraint(equalTo: bubble.bottomAnchor),
            restingBackgroundWidth,
        ]
        NSLayoutConstraint.activate(backgroundConstraints.filter { $0 !== backgroundTrailing })
        NSLayoutConstraint.activate([
            incomingAlignment,
            incomingEdge,
            bubbleEdge.widthAnchor.constraint(equalToConstant: 0),
            bubbleEdge.topAnchor.constraint(equalTo: bubble.topAnchor),
            bubbleEdge.bottomAnchor.constraint(equalTo: bubble.bottomAnchor),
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

    var representedMessageID: ChatMessage.ID?
    var bubbleFrame: CGRect { bubble.frame }
    var bubbleView: UIView { bubbleBackground }
    func attachMenuPreview(_ preview: UIView) {
        preview.frame.origin = CGPoint(x: outgoingAlignment.isActive ? -preview.bounds.width : 0, y: 0)
        bubbleEdge.addSubview(preview)
    }

    func setMenuSourceHidden(_ hidden: Bool) {
        bubble.isHidden = hidden
        bubbleBackground.isHidden = hidden
    }

    func setMenuSourceAlpha(_ alpha: CGFloat) {
        bubble.alpha = alpha
        bubbleBackground.alpha = alpha
    }

    /// The label that currently draws the text.
    var textView: UIView { isResizing ? animatedLabel : messageLabel }

    func setTrailingBubbleInset(_ inset: CGFloat) {
        outgoingAlignment.constant = -inset
    }

    func animateTrailingEdge(by delta: CGFloat, following resize: CABasicAnimation, in pane: CALayer) {
        guard outgoingAlignment.isActive else { return }
        let animation = resize.copy() as! CABasicAnimation
        animation.delegate = nil
        animation.keyPath = "position.x"
        animation.fromValue = delta
        animation.toValue = 0
        animation.isAdditive = true
        for layer in [bubble.layer, bubbleEdge.layer] {
            animation.beginTime = layer.convertTime(resize.beginTime, from: pane)
            layer.add(animation, forKey: "pane.trailing")
        }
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

    /// The label wraps for its final width at once. While the cell animates to its new size, the
    /// background and a second label are laid out on every frame for the size currently on screen.
    func beginAnimatedText() {
        // A reversal starts from the size on screen.
        resizeStart = bubbleBackground.bounds.size
        if !isResizing {
            isResizing = true
            // Auto Layout would place the background for the final size.
            resizingConstraints = backgroundConstraints.filter(\.isActive)
            NSLayoutConstraint.deactivate(resizingConstraints)
            bubbleBackground.translatesAutoresizingMaskIntoConstraints = true
            bubbleBackground.autoresizingMask = []
            animatedLabel.font = messageLabel.font
            animatedLabel.text = messageLabel.text
            animatedLabel.textColor = messageLabel.textColor
            animatedLabel.isHidden = false
            messageLabel.alpha = 0
        }
        layoutResizingBubble(resizeStart)
    }

    /// `progress` is how far the pane has moved to its new width, and `widthLimit` the widest
    /// bubble it allows at its size on screen.
    func updateAnimatedText(progress: CGFloat, widthLimit: CGFloat) {
        guard isResizing else { return }
        let final = bubble.bounds.size
        // The text keeps its side margins, so its line count follows the bubble's width. Change
        // the width while the bubble is at the taller end of its resize, where every line fits:
        // first when the bubble gets shorter, last when it gets taller.
        var widthProgress = progress
        if final.height < resizeStart.height - 0.5 {
            widthProgress = min(1, 2 * progress)
        } else if final.height > resizeStart.height + 0.5 {
            widthProgress = max(0, 2 * progress - 1)
        }
        let width = min(widthLimit, resizeStart.width + (final.width - resizeStart.width) * widthProgress)
        let height = bubble.layer.presentation()?.bounds.height ?? final.height
        layoutResizingBubble(CGSize(width: width, height: height))
    }

    private func layoutResizingBubble(_ size: CGSize) {
        bubbleBackground.frame = CGRect(
            x: outgoingAlignment.isActive ? -size.width : 0, y: 0, width: size.width, height: size.height
        )
        let textWidth = size.width - 2 * Self.textInset
        let height = ceil(animatedLabel.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude)).height)
        // Text that is briefly taller than its bubble keeps its last baseline and descenders inside.
        // The first line has spare room between its line box and the tops of its letters.
        let overflow = max(0, height - size.height)
        animatedLabel.frame = CGRect(
            x: Self.textInset, y: overflow > 0 ? -overflow : (size.height - height) / 2,
            width: textWidth, height: height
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
        bubbleBackground.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate(resizingConstraints)
        resizingConstraints = []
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
        finishAnimatedText()
        if outgoingAlignment.isActive != isOutgoing {
            (isOutgoing ? incomingAlignment : outgoingAlignment).isActive = false
            (isOutgoing ? incomingEdge : outgoingEdge).isActive = false
            (isOutgoing ? outgoingEdge : incomingEdge).isActive = true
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
