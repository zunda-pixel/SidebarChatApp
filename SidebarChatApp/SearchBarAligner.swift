import UIKit
import UIKitCorePrivate

/// UIKit can replace and reposition its floating search independently of the moving list.
/// Correct the whole rendering host after layout so its field and glass follow the live pane.
@MainActor
final class SearchBarAligner: NSObject {
    var list: UIView?
    private var link: UIUpdateLink?
    private weak var host: UIView?
    var appliedOffset: CGFloat { host?.layer.transform.m41 ?? 0 }
    private var automaticFinish = false
    private var started: CFTimeInterval = 0
    private var finishing = false
    private var settledFrames = 0
    private var previousTarget: CGFloat?
    func start(contact: Bool = false) {
        automaticFinish = contact
        started = CACurrentMediaTime()
        finishing = false
        settledFrames = 0
        previousTarget = nil
        guard link == nil else { return }
        guard let list else { return }
        let link = UIUpdateLink(view: list)
        // Also correct the field just before each commit, so a layout change UIKit makes in that
        // commit is drawn already corrected.
        link.addAction(to: .beforeCATransactionCommit) { [weak self] _, _ in
            self?.tick(counting: false)
        }
        link.addAction(to: .afterCATransactionCommit) { [weak self] _, _ in self?.tick() }
        self.link = link
        link.requiresContinuousUpdates = true
        link.isEnabled = true
    }
    func finish() { finishing = true }
    func stop() {
        link?.isEnabled = false
        link = nil
        host?.layer.transform = CATransform3DIdentity
        host = nil
    }
    func tick(counting: Bool = true) {
        guard link != nil else { return }
        guard let list, let window = list.window else {
            if automaticFinish { stop() }
            return
        }
        let glass = floatingSearchControl(in: window)
        // Between animations, use the layout that the next commit draws. Its presentation still
        // shows the previous frame, so a layout change, such as the list column narrowing when a
        // transition completes, would otherwise be corrected one frame late.
        let animating = isAnimating(list.layer) || glass.map { isAnimating($0.layer) } == true
        let drawn: (CALayer) -> CALayer = { animating ? $0.presentation() ?? $0 : $0 }
        let layer = drawn(list.layer)
        let root = drawn(window.layer)
        let left = layer.convert(layer.bounds.origin, to: root).x
        let right = layer.convert(CGPoint(x: layer.bounds.maxX, y: 0), to: root).x
        if automaticFinish, CACurrentMediaTime() - started > 0.3 {
            let settled = list.convert(list.bounds, to: window)
            finishing = abs(left - settled.minX) < 0.5 && abs(right - settled.maxX) < 0.5
        }
        guard let glass, let hosting = floatingBarRenderingHost(containing: glass) else {
            if finishing { stop() }
            return
        }
        if host !== hosting { host = hosting }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width = min(440, right - left - 40)
        let target = (left + right - width) / 2
        // UIKit also animates the field inside the host toward its new layout. Measure where the
        // field is drawn, not its layout frame, so the correction follows what is on screen.
        let actual = drawn(glass.layer).convert(CGPoint.zero, to: root).x
        let previousOffset = drawn(hosting.layer).transform.m41
        let offset = previousOffset + target - actual
        if abs(hosting.layer.transform.m41 - offset) > 0.1 {
            hosting.layer.transform = CATransform3DMakeTranslation(offset, 0, 0)
        }
        if counting {
            settledFrames = previousTarget.map { abs($0 - target) < 0.1 } == true
                ? settledFrames + 1
                : 0
            previousTarget = target
        }
        if counting && finishing && settledFrames >= 6 && abs(offset) < 0.5 {
            stop()
        }
        CATransaction.commit()
        CATransaction.flush()
    }

    private func isAnimating(_ layer: CALayer) -> Bool {
        var current: CALayer? = layer
        while let layer = current {
            if layer.animationKeys()?.isEmpty == false { return true }
            current = layer.superlayer
        }
        return false
    }
}
