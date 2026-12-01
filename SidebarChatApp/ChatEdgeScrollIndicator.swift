import UIKit

@MainActor
final class ChatEdgeScrollIndicator {
    private let thumb = UIView()
    private var hideWork: DispatchWorkItem?
    private weak var trackedScrollView: UIScrollView?

    init() {
        thumb.backgroundColor = .label.withAlphaComponent(0.4)
        thumb.layer.cornerRadius = 1.5
        thumb.isUserInteractionEnabled = false
        thumb.alpha = 0
    }

    func detach() {
        hideWork?.cancel()
        thumb.isHidden = true
        thumb.layer.removeAllAnimations()
        thumb.alpha = 0
        thumb.removeFromSuperview()
        trackedScrollView = nil
    }

    func update(_ scrollView: UIScrollView, show: Bool = false) {
        let viewport = scrollView.convert(scrollView.bounds, to: scrollView.window)
        guard let window = scrollView.window,
              window.bounds.maxX - viewport.maxX > 6 else {
            scrollView.showsVerticalScrollIndicator = true
            detach()
            return
        }
        if trackedScrollView !== scrollView {
            detach()
            trackedScrollView = scrollView
        }
        if thumb.superview !== window {
            window.addSubview(thumb)
        }
        scrollView.showsVerticalScrollIndicator = false
        let insets = scrollView.adjustedContentInset
        let trackHeight = viewport.height - insets.top - insets.bottom - 6
        let scrollRange = scrollView.contentSize.height + insets.top + insets.bottom - viewport.height
        guard trackHeight > 0, scrollRange > 0 else {
            thumb.alpha = 0
            return
        }

        let thumbHeight = min(trackHeight, max(24, trackHeight * viewport.height / (viewport.height + scrollRange)))
        let offsetProgress = min(1, max(0, (scrollView.contentOffset.y + insets.top) / scrollRange))
        let isFlipped = scrollView.transform.d < 0
        let progress = isFlipped ? 1 - offsetProgress : offsetProgress
        let topInset = isFlipped ? insets.bottom : insets.top
        thumb.frame = CGRect(
            x: window.bounds.maxX - 6,
            y: viewport.minY + topInset + 3 + (trackHeight - thumbHeight) * progress,
            width: 3,
            height: thumbHeight
        )

        guard show else { return }
        hideWork?.cancel()
        thumb.layer.removeAllAnimations()
        thumb.isHidden = false
        thumb.alpha = 1
        let hide = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.25) { self?.thumb.alpha = 0 }
        }
        hideWork = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: hide)
    }

}
