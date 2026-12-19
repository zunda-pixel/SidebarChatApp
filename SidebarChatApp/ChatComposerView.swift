import UIKit

final class ChatComposerView: UIView, UITextViewDelegate {
    static let minimumHeight: CGFloat = 44
    static let glassInset: CGFloat = 1.5

    private let editor = UITextView()
    private let placeholder = UILabel()
    private let background = UIVisualEffectView()
    private lazy var preferredHeight = heightAnchor.constraint(
        equalToConstant: Self.minimumHeight
    )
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

        var sendStyle = UIButton.Configuration.filled()
        sendStyle.image = UIImage(systemName: "arrow.up")
        sendStyle.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            pointSize: 15,
            weight: .semibold
        )
        sendStyle.baseForegroundColor = .white
        sendStyle.cornerStyle = .fixed
        sendStyle.background.cornerRadius = 14
        sendStyle.background.backgroundInsets = .init(top: 8, leading: 3, bottom: 8, trailing: 3)
        sendStyle.contentInsets = .init(top: 0, leading: 0, bottom: 0, trailing: 0)
        sendButton.configuration = sendStyle
        sendButton.accessibilityLabel = "Send"
        sendButton.isHidden = true
        let sendWidth = sendButton.widthAnchor.constraint(equalToConstant: Self.minimumHeight)
        sendWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            sendWidth,
            sendButton.heightAnchor.constraint(equalToConstant: Self.minimumHeight)
        ])
        sendButton.addAction(
            UIAction { [weak self] _ in self?.onSend?() },
            for: .primaryActionTriggered
        )

        // Messages uses regular, interactive glass on its text-entry surface.
        let inputGlass = UIGlassEffect(style: .regular)
        inputGlass.isInteractive = true
        background.effect = inputGlass
        background.cornerConfiguration = .capsule(maximumRadius: 21)
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        insertSubview(background, at: 0)
        // Keep the 44 pt controls tappable around the 41 pt glass capsule.
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.topAnchor.constraint(equalTo: topAnchor, constant: Self.glassInset),
            background.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.glassInset)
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

    override func layoutSubviews() {
        super.layoutSubviews()
        guard editor.bounds.width > 0 else { return }
        let fittingHeight = ceil(editor.sizeThatFits(
            CGSize(width: editor.bounds.width, height: .greatestFiniteMagnitude)
        ).height)
        preferredHeight.constant = max(Self.minimumHeight, fittingHeight)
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
