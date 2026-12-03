import UIKit
import UIKitCorePrivate

/// UIKit animates the detail navigation title's inset separately from the panes.
/// While the panes move, this corrects only the title's rendering on every frame,
/// so it stays at the detail pane's leading edge.
@MainActor
final class DetailTitleAligner: NSObject {
    struct Geometry {
        var navigationBar: UINavigationBar
        var listColumn: UIView
        var list: UIView
        var window: UIWindow
    }

    private let titleInset: CGFloat = 20
    private let geometry: () -> Geometry?
    private let onSettle: () -> Void
    private var link: CADisplayLink?
    private weak var control: UIView?
    private var restingTransform = CATransform3DIdentity
    private var alignsOutgoingTitle = false
    private var sample: (paneX: CGFloat, titleX: CGFloat)?
    private var finishing: (since: CFTimeInterval, settledFrames: Int)?

    var isActive: Bool { link != nil }

    /// `onSettle` runs when the correction ends on its own after `finish()`.
    init(geometry: @escaping () -> Geometry?, onSettle: @escaping () -> Void) {
        self.geometry = geometry
        self.onSettle = onSettle
    }

    /// Returns whether the correction was idle before this call.
    @discardableResult
    func start(outgoing: Bool) -> Bool {
        alignsOutgoingTitle = outgoing
        // A new transition takes over a correction that was waiting for the title to settle.
        finishing = nil
        guard link == nil else { return false }
        let link = CADisplayLink(target: self, selector: #selector(correct(_:)))
        self.link = link
        link.add(to: .main, forMode: .common)
        return true
    }

    /// UIKit's own title animation can outlast the panes. Keep correcting until it settles,
    /// so the title does not fall back to an intermediate position when the panes stop.
    func finish() {
        guard link != nil else { return }
        finishing = (CACurrentMediaTime(), 0)
    }

    func stop() {
        sample = nil
        finishing = nil
        link?.invalidate()
        link = nil
        if let control {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            control.layer.sublayerTransform = restingTransform
            CATransaction.commit()
        }
        control = nil
    }

    @objc private func correct(_ link: CADisplayLink) {
        guard let geometry = geometry() else { return }
        if control == nil {
            guard let control = navigationBarTitleControl(in: geometry.navigationBar) else { return }
            self.control = control
            restingTransform = control.layer.sublayerTransform
        }
        guard let control,
              let titleLayer = control.layer.presentation(),
              let columnLayer = geometry.listColumn.layer.presentation(),
              let listLayer = geometry.list.layer.presentation(),
              let windowLayer = geometry.window.layer.presentation() else { return }
        let titleX = titleLayer.convert(titleLayer.bounds.origin, to: windowLayer).x
        func trailing(_ layer: CALayer) -> CGFloat {
            layer.convert(CGPoint(x: layer.bounds.maxX, y: layer.bounds.minY), to: windowLayer).x
        }
        // The list column covers the detail. When a reversal leaves the column wider than the
        // list, start the incoming title after the column so the column does not cover it.
        var paneX = alignsOutgoingTitle ? trailing(columnLayer) : max(trailing(listLayer), trailing(columnLayer))
        #if ANIMATION_TESTING_DEFECTS
        paneX = ExperimentalDefects.titlePaneX(paneX)
        #endif
        if let finishing, let previous = sample {
            let settled = abs(paneX - previous.paneX) < 0.25 && abs(titleX - previous.titleX) < 0.25
            let settledFrames = settled ? finishing.settledFrames + 1 : 0
            self.finishing = (finishing.since, settledFrames)
            if settledFrames >= 3 || CACurrentMediaTime() - finishing.since > 1 {
                stop()
                onSettle()
                return
            }
        }
        sample = (paneX, titleX)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        control.layer.sublayerTransform = CATransform3DTranslate(restingTransform, paneX + titleInset - titleX, 0, 0)
        CATransaction.commit()
    }
}
