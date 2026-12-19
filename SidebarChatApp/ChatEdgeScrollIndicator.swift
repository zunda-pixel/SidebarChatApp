import UIKit

@MainActor
final class ChatEdgeScrollIndicator {
    private let thumb = UIView()
    private var hideWork: DispatchWorkItem?
    private var hideDeadline: DispatchTime = .now()
    private weak var trackedScrollView: UIScrollView?

    init() {
        thumb.backgroundColor = .label.withAlphaComponent(0.4)
        thumb.layer.cornerRadius = 1.5
        thumb.isUserInteractionEnabled = false
        thumb.alpha = 0
    }

    func detach() {
        guard trackedScrollView != nil || thumb.superview != nil else { return }
        hideWork?.cancel()
        hideWork = nil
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
            if !scrollView.showsVerticalScrollIndicator {
                scrollView.showsVerticalScrollIndicator = true
            }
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
        if scrollView.showsVerticalScrollIndicator {
            scrollView.showsVerticalScrollIndicator = false
        }
        let insets = scrollView.adjustedContentInset
        let trackHeight = viewport.height - insets.top - insets.bottom - 6
        let scrollRange = scrollView.contentSize.height + insets.top + insets.bottom - viewport.height
        guard trackHeight > 0, scrollRange > 0 else {
            thumb.alpha = 0
            return
        }

        let thumbHeight = min(
            trackHeight,
            max(24, trackHeight * viewport.height / (viewport.height + scrollRange))
        )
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
        if thumb.alpha != 1 {
            thumb.layer.removeAllAnimations()
            thumb.alpha = 1
        }
        if thumb.isHidden { thumb.isHidden = false }
        hideDeadline = .now() + 0.45
        if hideWork == nil { scheduleHide() }
    }

    private func scheduleHide() {
        let hide = DispatchWorkItem { [weak self] in
            guard let self else { return }
            hideWork = nil
            if DispatchTime.now() < hideDeadline {
                scheduleHide()
            } else {
                UIView.animate(withDuration: 0.25) { self.thumb.alpha = 0 }
            }
        }
        hideWork = hide
        DispatchQueue.main.asyncAfter(deadline: hideDeadline, execute: hide)
    }

}
