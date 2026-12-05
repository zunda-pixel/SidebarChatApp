import UIKit

@MainActor
@discardableResult
func addChatInputBar(
    _ bar: UIView,
    to host: UIView,
    horizontalInset: CGFloat = 16,
    leadingInset: CGFloat? = nil,
    minimumHeight: CGFloat = 44
) -> NSLayoutConstraint {
    bar.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(bar)
    let trailing = bar.trailingAnchor.constraint(
        equalTo: host.safeAreaLayoutGuide.trailingAnchor,
        constant: -horizontalInset
    )
    NSLayoutConstraint.activate([
        bar.leadingAnchor.constraint(
            equalTo: host.safeAreaLayoutGuide.leadingAnchor,
            constant: leadingInset ?? horizontalInset
        ),
        trailing,
        bar.heightAnchor.constraint(greaterThanOrEqualToConstant: minimumHeight)
    ])
    return trailing
}

@MainActor
@discardableResult
func installChatInputBar(
    _ bar: ChatComposerView,
    in host: UIView,
    below content: UIView,
    horizontalInset: CGFloat = 16,
    tracksKeyboardFocus: Bool = false
) -> NSLayoutConstraint {
    let trailing = addChatInputBar(bar, to: host, horizontalInset: horizontalInset)
    // Leave space for the most recent message as the composer grows.
    let topLimit = bar.topAnchor.constraint(greaterThanOrEqualTo: host.safeAreaLayoutGuide.topAnchor, constant: 64)
    topLimit.priority = UILayoutPriority(999)
    topLimit.isActive = true

    // The glass ends 1.5 pt inside the composer, so its visible gap is 28 pt.
    let bottomInset: CGFloat = 26.5
    let keyboard = host.keyboardLayoutGuide
    keyboard.usesBottomSafeArea = false
    let restingPosition = bar.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -bottomInset)
    restingPosition.priority = UILayoutPriority(900)
    restingPosition.isActive = true

    let aboveKeyboard = [
        bar.bottomAnchor.constraint(lessThanOrEqualTo: keyboard.topAnchor, constant: -8),
        content.bottomAnchor.constraint(equalTo: keyboard.topAnchor)
    ]
    let fullHeight = content.bottomAnchor.constraint(equalTo: host.bottomAnchor)
    guard tracksKeyboardFocus else {
        NSLayoutConstraint.activate(aboveKeyboard)
        return trailing
    }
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
