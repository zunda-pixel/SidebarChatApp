import UIKit

final class ChatComposerView: UIView {
    let textField = UITextField()
    private let sendButton = UIButton(type: .system)

    var onTextChanged: (() -> Void)?
    var onSend: (() -> Void)?

    var text: String {
        get { textField.text ?? "" }
        set {
            textField.text = newValue
            updateSendButtonVisibility()
        }
    }

    init() {
        super.init(frame: .zero)
        textField.placeholder = "Message"
        textField.accessibilityLabel = "Message"
        textField.adjustsFontForContentSizeCategory = true
        textField.font = .preferredFont(forTextStyle: .body)
        textField.returnKeyType = .send
        textField.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            updateSendButtonVisibility()
            onTextChanged?()
        }, for: .editingChanged)
        textField.addAction(UIAction { [weak self] _ in self?.onSend?() }, for: .editingDidEndOnExit)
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

        let background = UIVisualEffectView(effect: UIGlassEffect())
        background.cornerConfiguration = .capsule()
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)
        // Keep the 44 pt controls tappable around the 41 pt glass capsule.
        let glassInset: CGFloat = 1.5
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.topAnchor.constraint(equalTo: topAnchor, constant: glassInset),
            background.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -glassInset)
        ])
        let content = UIStackView(arrangedSubviews: [textField, sendButton])
        content.alignment = .center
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
            textField.heightAnchor.constraint(equalTo: content.heightAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateSendButtonVisibility() {
        sendButton.isHidden = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

#Preview("Message Composer", traits: .fixedLayout(width: 320, height: 44)) {
    let composer = ChatComposerView()
    composer.text = "Message draft"
    return composer
}
