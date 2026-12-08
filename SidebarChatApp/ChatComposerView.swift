import UIKit

final class ChatComposerView: UIView, UITextViewDelegate {
    private let editor = UITextView()
    private let placeholder = UILabel()
    private let background = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    private lazy var preferredHeight = heightAnchor.constraint(equalToConstant: 44)
    private let sendButton = UIButton(type: .system)

    var onTextChanged: (() -> Void)?
    var onFocusChanged: ((Bool) -> Void)?
    var onLayout: (() -> Void)?
    var onSend: (() -> Void)?

    var text: String {
        get { editor.text ?? "" }
        set {
            guard text != newValue else { return }
            editor.text = newValue
            updateDraftAppearance()
        }
    }

    init() {
        super.init(frame: .zero)
        editor.delegate = self
        editor.accessibilityLabel = "Message"
        editor.backgroundColor = .clear
        editor.adjustsFontForContentSizeCategory = true
        editor.font = .preferredFont(forTextStyle: .body)
        editor.textColor = .label
        editor.textContainer.lineFragmentPadding = 0
        editor.textContainerInset = .init(top: 10.5, left: 0, bottom: 10.5, right: 0)
        editor.contentInsetAdjustmentBehavior = .never
        editor.alwaysBounceVertical = false
        editor.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        editor.returnKeyType = .default

        placeholder.text = "Message"
        placeholder.font = editor.font
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.textColor = .placeholderText
        placeholder.isAccessibilityElement = false
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(placeholder)

        preferredHeight.priority = .defaultHigh
        preferredHeight.isActive = true
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (composer: Self, _) in
            composer.setNeedsLayout()
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (composer: Self, _) in
            composer.updateInputMaterial()
        }

        var sendStyle = UIButton.Configuration.filled()
        sendStyle.image = UIImage(systemName: "arrow.up")
        sendStyle.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        sendStyle.baseForegroundColor = .white
        sendStyle.cornerStyle = .fixed
        sendStyle.background.cornerRadius = 14
        sendStyle.background.backgroundInsets = .init(top: 8, leading: 3, bottom: 8, trailing: 3)
        sendStyle.contentInsets = .init(top: 0, leading: 0, bottom: 0, trailing: 0)
        sendButton.configuration = sendStyle
        sendButton.accessibilityLabel = "Send"
        sendButton.isHidden = true
        let sendWidth = sendButton.widthAnchor.constraint(equalToConstant: 44)
        sendWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            sendWidth,
            sendButton.heightAnchor.constraint(equalToConstant: 44)
        ])
        sendButton.addAction(UIAction { [weak self] _ in self?.onSend?() }, for: .primaryActionTriggered)

        // Text entry needs a blurred material, rather than the refracting surface
        // of a standalone glass button, so scrolling message text stays softened.
        background.cornerConfiguration = .capsule(maximumRadius: 21)
        background.clipsToBounds = true
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        insertSubview(background, at: 0)
        // Keep the 44 pt controls tappable around the 41 pt glass capsule.
        let glassInset: CGFloat = 1.5
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.topAnchor.constraint(equalTo: topAnchor, constant: glassInset),
            background.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -glassInset)
        ])
        let content = UIStackView(arrangedSubviews: [editor, sendButton])
        content.alignment = .bottom
        content.isLayoutMarginsRelativeArrangement = true
        content.insetsLayoutMarginsFromSafeArea = false
        content.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 4)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            editor.heightAnchor.constraint(equalTo: content.heightAnchor),
            placeholder.leadingAnchor.constraint(equalTo: editor.leadingAnchor),
            placeholder.centerYAnchor.constraint(equalTo: editor.centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateInputMaterial()
    }

    private func updateInputMaterial() {
        guard window != nil else { return }
        // Match perceived input opacity in each appearance without stacking fills.
        let style: UIBlurEffect.Style = traitCollection.userInterfaceStyle == .dark
            ? .systemUltraThinMaterial : .systemMaterial
        background.effect = UIBlurEffect(style: style)
        background.layer.borderWidth = 1 / max(1, traitCollection.displayScale)
        background.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard editor.bounds.width > 0 else { return }
        let fittingHeight = ceil(editor.sizeThatFits(
            CGSize(width: editor.bounds.width, height: .greatestFiniteMagnitude)
        ).height)
        preferredHeight.constant = max(44, fittingHeight)
        onLayout?()
    }

    /// Inserts text through the editor, as the keyboard does, for scripted scenarios.
    func insertTextForTesting(_ text: String) {
        editor.insertText(text)
    }

    /// Sends the draft, as the Send button does, for scripted scenarios.
    func sendForTesting() {
        onSend?()
    }

    func textViewDidChange(_ textView: UITextView) {
        updateDraftAppearance()
        onTextChanged?()
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        onFocusChanged?(true)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        onFocusChanged?(false)
    }

    private func updateDraftAppearance() {
        placeholder.isHidden = !text.isEmpty
        sendButton.isHidden = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        setNeedsLayout()
    }
}

#Preview("Message Composer", traits: .fixedLayout(width: 320, height: 44)) {
    let composer = ChatComposerView()
    composer.text = "Message draft"
    return composer
}
