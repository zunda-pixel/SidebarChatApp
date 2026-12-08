import AnimationTesting
import UIKit
import UIKitCorePrivate

/// UIKit animates the detail navigation title's inset separately from the panes.
/// While the panes move, this corrects only the title's rendering on every frame,
/// so it stays at the detail pane's leading edge.
@MainActor
final class DetailTitleAligner: NSObject {
    enum Handoff: Equatable {
        case conversation, contact

        var eventName: StaticString {
            switch self {
            case .conversation: "title.openHostRestore"
            case .contact: "title.hostRestore"
            }
        }
    }

    struct Geometry {
        var navigationBar: UINavigationBar
        var listColumn: UIView
        var list: UIView
        var pane: UIView
        var window: UIWindow
    }

    private let titleInset: CGFloat = 20
    private let geometry: () -> Geometry?
    private let onSettle: () -> Void
    private var link: CADisplayLink?
    private var contactLink: UIUpdateLink?
    private weak var control: UIView?
    private var restingTransform = CATransform3DIdentity
    private var alignsOutgoingTitle = false
    private var followsPane = false
    private var handoff = Handoff.contact
    private var contactAnimationTime: CFTimeInterval?
    private var titleParent: UIView?
    private var titleFrame = CGRect.zero
    private var titleIndex = 0
    private var titleConstraints: [NSLayoutConstraint] = []
    private var titleTranslates = true
    private var sample: (paneX: CGFloat, titleX: CGFloat)?
    private var finishing: (since: CFTimeInterval, settledFrames: Int)?

    var isActive: Bool { link != nil || contactLink != nil }

    /// `onSettle` runs when the correction ends on its own after `finish()`.
    init(geometry: @escaping () -> Geometry?, onSettle: @escaping () -> Void) {
        self.geometry = geometry
        self.onSettle = onSettle
    }

    /// Returns whether the correction was idle before this call.
    @discardableResult
    func start(outgoing: Bool, followingPane: Bool = false, handoff: Handoff = .contact) -> Bool {
        if followsPane != followingPane || self.handoff != handoff
            || (!isActive && control != nil && !followingPane) { stop() }
        self.handoff = handoff
        alignsOutgoingTitle = outgoing
        followsPane = followingPane
        // A new transition takes over a correction that was waiting for the title to settle.
        finishing = followingPane ? (CACurrentMediaTime(), 0) : nil
        guard !isActive else { return false }
        if followingPane, let view = geometry()?.pane {
            let update = UIUpdateLink(view: view)
            update.addAction(to: .afterCATransactionCommit) { [weak self] _, _ in self?.correctTitle() }
            update.requiresContinuousUpdates = true
            contactLink = update
            update.isEnabled = true
            if handoff == .conversation {
                // Attach the live title before its first moving frame.
                AppInstrumentation.shared.measure("title.prepare") { correctTitle() }
                CATransaction.flush()
            }
            return true
        }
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
        let restoration = titleParent.map { _ in AppInstrumentation.shared.begin(handoff.eventName) }
        defer {
            if let restoration { AppInstrumentation.shared.end(restoration) }
        }
        contactLink?.isEnabled = false
        contactLink = nil
        contactAnimationTime = nil
        control?.layer.removeAnimation(forKey: "contact.paneLeading")
        sample = nil
        finishing = nil
        link?.invalidate()
        link = nil
        if let control {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if let titleParent {
                control.removeFromSuperview()
                titleParent.insertSubview(control, at: min(titleIndex, titleParent.subviews.count))
                control.translatesAutoresizingMaskIntoConstraints = titleTranslates
                control.frame = titleFrame
                NSLayoutConstraint.activate(titleConstraints)
                // Settle the native host before committing the reparented control.
                titleParent.layoutIfNeeded()
                self.titleParent = nil
                titleConstraints = []
            }
            control.layer.sublayerTransform = restingTransform
            CATransaction.commit()
            CATransaction.flush()
        }
        control = nil
    }

    @objc private func correct(_ link: CADisplayLink) { correctTitle() }

    private func correctTitle() {
        guard let geometry = geometry() else { return }
        if control == nil {
            guard let control = navigationBarTitleControl(in: geometry.navigationBar) else { return }
            self.control = control
            restingTransform = control.layer.sublayerTransform
        }
        // Keep the live control in its own bar, outside UIKit's independently moving title host.
        if followsPane, let control, titleParent == nil, let parent = control.superview {
            titleParent = parent
            titleFrame = control.frame
            titleIndex = parent.subviews.firstIndex(of: control) ?? 0
            titleTranslates = control.translatesAutoresizingMaskIntoConstraints
            var ancestor: UIView? = parent
            while let view = ancestor {
                titleConstraints += view.constraints.filter { $0.firstItem === control || $0.secondItem === control }
                ancestor = view.superview
            }
            NSLayoutConstraint.deactivate(titleConstraints)
            control.removeFromSuperview()
            geometry.navigationBar.addSubview(control)
            control.translatesAutoresizingMaskIntoConstraints = true
        }
        guard let control,
              let titleLayer = control.layer.presentation(),
              let windowLayer = geometry.window.layer.presentation() else { return }
        let titleX = titleLayer.convert(titleLayer.bounds.origin, to: windowLayer).x
        func trailing(_ layer: CALayer) -> CGFloat {
            layer.convert(CGPoint(x: layer.bounds.maxX, y: layer.bounds.minY), to: windowLayer).x
        }
        // The list column covers the detail. When a reversal leaves the column wider than the
        // list, start the incoming title after the column so the column does not cover it.
        var paneX: CGFloat
        if followsPane {
            let paneLayer = geometry.pane.layer.presentation() ?? geometry.pane.layer
            paneX = paneLayer.convert(paneLayer.bounds.origin, to: windowLayer).x
        } else {
            guard let columnLayer = geometry.listColumn.layer.presentation(),
                  let listLayer = geometry.list.layer.presentation() else { return }
            paneX = alignsOutgoingTitle ? trailing(columnLayer) : max(trailing(listLayer), trailing(columnLayer))
        }
        #if ANIMATION_TESTING_DEFECTS
        paneX = ExperimentalDefects.titlePaneX(paneX)
        #endif
        // A stationary corrected title can hide UIKit's still-moving inset.
        let sampledTitleX: CGFloat
        if followsPane, let parent = titleParent {
            let layer = parent.layer.presentation() ?? parent.layer
            sampledTitleX = layer.convert(titleFrame.origin, to: windowLayer).x
        } else {
            sampledTitleX = titleX
        }
        if let finishing, let previous = sample {
            let paneLayer = geometry.pane.layer.presentation() ?? geometry.pane.layer
            let renderedPane = paneLayer.convert(paneLayer.bounds, to: windowLayer)
            let finalPane = geometry.pane.convert(geometry.pane.bounds, to: geometry.window)
            let paneFinished = !followsPane || (abs(renderedPane.minX - finalPane.minX) < 0.5
                && abs(renderedPane.width - finalPane.width) < 0.5)
            // Slow native inset springs can move less than 0.25 pt per frame while
            // still being visibly offset. Hand back only when both placements match.
            let handoffTolerance = 0.25 / max(1, geometry.window.traitCollection.displayScale)
            let nativeTitleAligned = !followsPane || abs(sampledTitleX - paneX - titleInset) <= handoffTolerance
            let settled = paneFinished && nativeTitleAligned && abs(paneX - previous.paneX) < 0.25
                && abs(sampledTitleX - previous.titleX) < 0.25
            let settledFrames = settled ? finishing.settledFrames + 1 : 0
            self.finishing = (finishing.since, settledFrames)
            let elapsed = CACurrentMediaTime() - finishing.since
            if (settledFrames >= (followsPane ? 18 : 3) && (!followsPane || elapsed > 0.3)) || (!followsPane && elapsed > 1) {
                stop()
                onSettle()
                return
            }
        }
        sample = (paneX, sampledTitleX)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if followsPane {
            let modelPaneX = geometry.pane.layer.convert(geometry.pane.layer.bounds.origin, to: geometry.window.layer).x
            let bar = geometry.navigationBar
            let target = bar.convert(CGPoint(x: modelPaneX + titleInset, y: 0), from: geometry.window).x
            let top = titleParent.map { $0.convert(titleFrame, to: bar).minY } ?? control.frame.minY
            control.frame = CGRect(x: target, y: top, width: titleFrame.width, height: titleFrame.height)
            followPaneAnimation(geometry.pane.layer, with: control.layer)
        } else {
            control.layer.sublayerTransform = CATransform3DTranslate(restingTransform, paneX + titleInset - titleX, 0, 0)
        }
        CATransaction.commit()
        if followsPane { CATransaction.flush() }
    }

    /// The pane's spring runs on the render server. Reuse its leading-edge animation
    /// so the title follows the same frame, rather than sampling the previous frame.
    private func followPaneAnimation(_ pane: CALayer, with title: CALayer) {
        guard let position = pane.animation(forKey: "position") as? CABasicAnimation,
              contactAnimationTime != position.beginTime,
              let from = position.fromValue as? NSValue else { return }
        let to = (position.toValue as? NSValue)?.cgPointValue ?? pane.position
        var leadingDelta = from.cgPointValue.x - (position.isAdditive ? 0 : to.x)
        if let bounds = pane.animation(forKey: "bounds.size") as? CABasicAnimation,
           let fromSize = bounds.fromValue as? NSValue {
            let toSize = (bounds.toValue as? NSValue)?.cgSizeValue ?? pane.bounds.size
            leadingDelta -= pane.anchorPoint.x * (fromSize.cgSizeValue.width - (bounds.isAdditive ? 0 : toSize.width))
        }
        let animation = position.copy() as! CABasicAnimation
        animation.delegate = nil
        animation.keyPath = "position.x"
        animation.fromValue = leadingDelta
        animation.toValue = 0
        animation.isAdditive = true
        animation.beginTime = title.convertTime(position.beginTime, from: pane)
        title.add(animation, forKey: "contact.paneLeading")
        contactAnimationTime = position.beginTime
    }

}
