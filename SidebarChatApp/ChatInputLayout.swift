import UIKit

@MainActor
@discardableResult
func installChatInputBar(
    _ bar: ChatComposerView,
    in host: UIView,
    below content: UIView,
    tracksKeyboardFocus: Bool = false
) -> NSLayoutConstraint {
    bar.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(bar)
    let guide = host.safeAreaLayoutGuide
    let inset = ChatMessagesViewController.horizontalInset
    let trailing = bar.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -inset)
    NSLayoutConstraint.activate([
        bar.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: inset),
        trailing,
        bar.heightAnchor.constraint(greaterThanOrEqualToConstant: ChatComposerView.minimumHeight)
    ])

    // Leave space for the most recent message as the composer grows.
    let topLimit = bar.topAnchor.constraint(greaterThanOrEqualTo: guide.topAnchor, constant: 64)
    topLimit.priority = UILayoutPriority(999)
    topLimit.isActive = true

    let visibleBottomGap: CGFloat = 28
    let bottomInset = visibleBottomGap - ChatComposerView.glassInset
    let keyboard = host.keyboardLayoutGuide
    keyboard.usesBottomSafeArea = false
    let restingPosition = bar.bottomAnchor.constraint(
        equalTo: host.bottomAnchor,
        constant: -bottomInset
    )
    restingPosition.priority = UILayoutPriority(900)
    restingPosition.isActive = true

    let aboveKeyboard = [
        bar.bottomAnchor.constraint(lessThanOrEqualTo: keyboard.topAnchor, constant: -8),
        content.bottomAnchor.constraint(equalTo: keyboard.topAnchor)
    ]
    guard tracksKeyboardFocus else {
        NSLayoutConstraint.activate(aboveKeyboard)
        return trailing
    }
    let fullHeight = content.bottomAnchor.constraint(equalTo: host.bottomAnchor)
    fullHeight.isActive = true
    bar.onFocusChanged = { focused in
        if focused {
            fullHeight.isActive = false
            NSLayoutConstraint.activate(aboveKeyboard)
        } else {
            NSLayoutConstraint.deactivate(aboveKeyboard)
            fullHeight.isActive = true
        }
    }
    return trailing
}

extension UIScrollView {
    func reserveBottomSpace() {
        let systemInset = adjustedContentInset.bottom - contentInset.bottom
        let bottomInset = max(0, safeAreaInsets.bottom - systemInset)
        let halfPixel = 0.5 / max(1, traitCollection.displayScale)
        if abs(contentInset.bottom - bottomInset) >= halfPixel {
            contentInset.bottom = bottomInset
        }
    }
}
