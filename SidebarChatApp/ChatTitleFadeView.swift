import UIKit

final class ChatTitleFadeView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        translatesAutoresizingMaskIntoConstraints = false
        (layer as? CAGradientLayer)?.locations = [0, 0.6, 1]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateColor(_ color: UIColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        (layer as? CAGradientLayer)?.colors = [
            color.cgColor, color.withAlphaComponent(0.84).cgColor, color.withAlphaComponent(0).cgColor
        ]
        CATransaction.commit()
    }
}

#Preview("Chat Title Fade") {
    let fade = ChatTitleFadeView(frame: CGRect(x: 0, y: 0, width: 320, height: 84))
    fade.updateColor(.systemBackground)
    return fade
}
