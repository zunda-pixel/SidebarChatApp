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
    _ bar: UIView,
    in host: UIView,
    below content: UIView,
    horizontalInset: CGFloat = 16,
    tracking field: UITextField? = nil
) -> NSLayoutConstraint {
    let trailing = addChatInputBar(bar, to: host, horizontalInset: horizontalInset)
    // The glass ends 1.5 pt inside the composer, so its visible gap is 28 pt.
    positionBottomInput(bar, in: host, over: content, bottomInset: 26.5, tracking: field)
    return trailing
}

@MainActor
func positionBottomInput(
    _ bar: UIView,
    in host: UIView,
    over content: UIView,
    bottomInset: CGFloat,
    tracking field: UITextField?
) {
    let keyboard = host.keyboardLayoutGuide
    keyboard.usesBottomSafeArea = false
    let restingPosition = bar.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -bottomInset)
    restingPosition.priority = .defaultHigh
    restingPosition.isActive = true

    let aboveKeyboard = [
        bar.bottomAnchor.constraint(lessThanOrEqualTo: keyboard.topAnchor, constant: -8),
        content.bottomAnchor.constraint(equalTo: keyboard.topAnchor)
    ]
    let fullHeight = content.bottomAnchor.constraint(equalTo: host.bottomAnchor)
    guard let field else {
        NSLayoutConstraint.activate(aboveKeyboard)
        return
    }
    fullHeight.isActive = true
    field.addAction(UIAction { _ in
        fullHeight.isActive = false
        NSLayoutConstraint.activate(aboveKeyboard)
    }, for: .editingDidBegin)
    field.addAction(UIAction { _ in
        NSLayoutConstraint.deactivate(aboveKeyboard)
        fullHeight.isActive = true
    }, for: .editingDidEnd)
}

extension UIScrollView {
    func reserveBottomSpace(for bar: UIView?) {
        let systemInset = adjustedContentInset.bottom - contentInset.bottom
        var overlap: CGFloat = 0
        if let bar, !bar.isHidden, let host = superview, bar.window != nil {
            // The viewport frame stays fixed as the scroll view's bounds origin moves.
            let barFrame = host.convert(bar.bounds, from: bar)
            if frame.intersects(barFrame) {
                overlap = frame.maxY - barFrame.minY
            }
        }
        let bottomInset = max(0, safeAreaInsets.bottom - systemInset, overlap - systemInset)
        let halfPixel = 0.5 / max(1, traitCollection.displayScale)
        if abs(contentInset.bottom - bottomInset) >= halfPixel {
            contentInset.bottom = bottomInset
        }
    }
}
