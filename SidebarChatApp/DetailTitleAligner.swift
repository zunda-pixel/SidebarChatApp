import AnimationTesting
import UIKit

/// UIKit animates the detail navigation title's inset separately from the panes.
/// While the panes move, this corrects only the title's rendering on every frame,
/// so it stays at the detail pane's leading edge.
@MainActor
final class DetailTitleAligner: NSObject {
    enum Handoff: Equatable {
        case conversation, contact, divider, resize

        var eventName: StaticString {
            switch self {
            case .conversation: ChatEvent.openHostRestore.signpost
            case .contact: ChatEvent.contactHostRestore.signpost
            case .resize: ChatEvent.resizeHostRestore.signpost
            case .divider: ChatEvent.dividerHostRestore.signpost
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

    private enum Settling {
        static let paneTolerance: CGFloat = 0.5
        static let frameTolerance: CGFloat = 0.25
        static let hostToleranceInPixels: CGFloat = 0.25
        static let confirmationFrames = 3
        static let nativeSpringFrames = 18
        static let nativeSpringDelay: CFTimeInterval = 0.3
        static let listTrackingTimeout: CFTimeInterval = 1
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
    private struct PaneAnimationState: Equatable {
        var beginTime: CFTimeInterval
        var duration: CFTimeInterval
        var timeOffset: CFTimeInterval
        var speed: Float
        var from: CGFloat
        var to: CGFloat
    }
    private var paneAnimations: [String: PaneAnimationState] = [:]
    private var titleParent: UIView?
    private var titleOrigin = CGPoint.zero
    private var titleTop: CGFloat = 0
    private var titleIndex = 0
    private var titleConstraints: [NSLayoutConstraint] = []
    private var titleTranslates = true
    private var sample: (paneX: CGFloat, titleX: CGFloat)?
    private var finishing: (since: CFTimeInterval, settledFrames: Int)?

    var isActive: Bool { link != nil || contactLink != nil }
    var blocksDividerDrag: Bool { isActive && handoff != .divider }

    /// `onSettle` runs only when the correction ends on its own.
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
        // A conversation has an explicit animator completion. A paused or reversing
        // opening must not hand the title back just because the pane stopped moving.
        finishing = followingPane && handoff != .conversation ? (CACurrentMediaTime(), 0) : nil
        guard !isActive else { return false }
        if followingPane, let view = geometry()?.pane {
            let update = UIUpdateLink(view: view)
            update.addAction(to: .afterCATransactionCommit) { [weak self] _, _ in
                self?.correctTitle()
            }
            update.requiresContinuousUpdates = true
            contactLink = update
            update.isEnabled = true
            if handoff != .contact {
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

    /// The pane has finished opening. Its native title host may still be moving.
    func finishOpening() {
        guard isActive, handoff == .conversation else { return }
        finishing = (CACurrentMediaTime(), 0)
    }

    func stop() {
        let restoration = titleParent.map { _ in
            AppInstrumentation.shared.begin(handoff.eventName)
        }
        defer {
            if let restoration { AppInstrumentation.shared.end(restoration) }
        }
        contactLink?.isEnabled = false
        contactLink = nil
        for key in paneAnimations.keys {
            control?.layer.removeAnimation(forKey: "contact.paneLeading.\(key)")
        }
        paneAnimations = [:]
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
                control.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
                control.translatesAutoresizingMaskIntoConstraints = titleTranslates
                control.frame.origin = titleOrigin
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

    func layoutDividerTitle(at width: CGFloat) {
        guard handoff == .divider,
              titleParent != nil,
              let control,
              let geometry = geometry() else { return }
        let leading = CGPoint(x: width + titleInset, y: 0)
        control.frame.origin.x = geometry.navigationBar.convert(leading, from: geometry.listColumn).x
    }

    private func correctTitle() {
        guard let geometry = geometry() else { return }
        if control == nil {
            // During a reversal UIKit may retain an outgoing title host beside the new one.
            // Follow the navigation item’s current view rather than that stale host.
            guard let control = geometry.navigationBar.topItem?.titleView else { return }
            self.control = control
            restingTransform = control.layer.sublayerTransform
        }
        // Keep the live control in its own bar, outside UIKit's independently moving title host.
        if followsPane, let control, titleParent == nil, let parent = control.superview {
            titleParent = parent
            titleOrigin = control.frame.origin
            let barFrame = control.convert(control.bounds, to: geometry.navigationBar)
            titleTop = barFrame.minY
            titleIndex = parent.subviews.firstIndex(of: control) ?? 0
            titleTranslates = control.translatesAutoresizingMaskIntoConstraints
            var ancestor: UIView? = parent
            while let view = ancestor {
                titleConstraints += view.constraints.filter {
                    $0.firstItem === control || $0.secondItem === control
                }
                ancestor = view.superview
            }
            NSLayoutConstraint.deactivate(titleConstraints)
            // Keep the native title host’s text size while the bar hosts the control.
            control.traitOverrides.preferredContentSizeCategory =
                control.traitCollection.preferredContentSizeCategory
            control.removeFromSuperview()
            geometry.navigationBar.addSubview(control)
            control.translatesAutoresizingMaskIntoConstraints = true
            control.frame = barFrame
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
            paneX = alignsOutgoingTitle ? trailing(columnLayer) : max(
                trailing(listLayer),
                trailing(columnLayer)
            )
        }
        #if ANIMATION_TESTING_DEFECTS
        let titleDefectOffset = ExperimentalDefects.titlePaneX(paneX) - paneX
        paneX += titleDefectOffset
        #else
        let titleDefectOffset: CGFloat = 0
        #endif
        // A stationary corrected title can hide UIKit's still-moving inset.
        let sampledTitleX: CGFloat
        if followsPane, let parent = titleParent {
            let layer = parent.layer.presentation() ?? parent.layer
            sampledTitleX = layer.convert(titleOrigin, to: windowLayer).x
        } else {
            sampledTitleX = titleX
        }
        if let finishing, let previous = sample {
            let paneLayer = geometry.pane.layer.presentation() ?? geometry.pane.layer
            let renderedPane = paneLayer.convert(paneLayer.bounds, to: windowLayer)
            let finalPane = geometry.pane.convert(geometry.pane.bounds, to: geometry.window)
            let paneFinished = !followsPane
                || (abs(renderedPane.minX - finalPane.minX) < Settling.paneTolerance
                    && abs(renderedPane.width - finalPane.width) < Settling.paneTolerance)
            // Slow native inset springs can move less than 0.25 pt per frame while
            // still being visibly offset. Hand back only when both placements match.
            let handoffTolerance = Settling.hostToleranceInPixels
                / max(1, geometry.window.traitCollection.displayScale)
            let nativeTitleAligned = !followsPane
                || abs(sampledTitleX - paneX - titleInset) <= handoffTolerance
            let settled = paneFinished && nativeTitleAligned
                && abs(paneX - previous.paneX) < Settling.frameTolerance
                && abs(sampledTitleX - previous.titleX) < Settling.frameTolerance
            let settledFrames = settled ? finishing.settledFrames + 1 : 0
            self.finishing = (finishing.since, settledFrames)
            let elapsed = CACurrentMediaTime() - finishing.since
            let ready = handoff == .conversation
                ? settledFrames >= Settling.confirmationFrames
                : settledFrames >= Settling.nativeSpringFrames && elapsed > Settling.nativeSpringDelay
            if ready || (!followsPane && elapsed > Settling.listTrackingTimeout) {
                stop()
                onSettle()
                return
            }
        }
        sample = (paneX, sampledTitleX)
        guard handoff != .divider else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if followsPane {
            let modelPaneX = geometry.pane.layer.convert(
                geometry.pane.layer.bounds.origin,
                to: geometry.window.layer
            ).x
                + titleDefectOffset
            let bar = geometry.navigationBar
            let target = bar.convert(
                CGPoint(x: modelPaneX + titleInset, y: 0),
                from: geometry.window
            ).x
            // A row tap during opening may already have fitted the button to a new name.
            // Only its position belongs to the transition.
            let origin = CGPoint(x: target, y: titleTop)
            if control.frame.origin != origin { control.frame.origin = origin }
            followPaneAnimation(geometry.pane.layer, with: control.layer)
        } else {
            control.layer.sublayerTransform = CATransform3DTranslate(
                restingTransform,
                paneX + titleInset - titleX,
                0,
                0
            )
        }
        CATransaction.commit()
        if followsPane { CATransaction.flush() }
    }

    /// The pane's spring runs on the render server. Reuse its leading-edge animation
    /// so the title follows the same frame, rather than sampling the previous frame.
    private func followPaneAnimation(_ pane: CALayer, with title: CALayer) {
        var states: [String: PaneAnimationState] = [:]
        var sources: [String: CABasicAnimation] = [:]
        // UIKit retains several additive position and bounds animations when a spring reverses.
        // Preserve each one's timing rather than reading only the original "position" key.
        for key in pane.animationKeys() ?? [] {
            guard let animation = pane.animation(forKey: key) as? CABasicAnimation,
                  let from = animation.fromValue as? NSValue else { continue }
            let start: CGFloat
            let end: CGFloat
            switch animation.keyPath {
            case "position":
                let to = (animation.toValue as? NSValue)?.cgPointValue ?? pane.position
                start = from.cgPointValue.x - (animation.isAdditive ? 0 : to.x)
                end = animation.isAdditive ? to.x : 0
            case "bounds.size":
                let to = (animation.toValue as? NSValue)?.cgSizeValue ?? pane.bounds.size
                start = -pane.anchorPoint.x * (from.cgSizeValue.width - (animation.isAdditive ? 0 : to.width))
                end = animation.isAdditive ? -pane.anchorPoint.x * to.width : 0
            default:
                continue
            }
            states[key] = PaneAnimationState(
                beginTime: animation.beginTime,
                duration: animation.duration,
                timeOffset: animation.timeOffset,
                speed: animation.speed,
                from: start,
                to: end
            )
            sources[key] = animation
        }
        guard states != paneAnimations else { return }
        for key in paneAnimations.keys {
            title.removeAnimation(forKey: "contact.paneLeading.\(key)")
        }
        for (key, state) in states {
            guard let source = sources[key] else { continue }
            let animation: CABasicAnimation
            if let spring = source as? CASpringAnimation {
                let copy = CASpringAnimation(keyPath: "position")
                copy.mass = spring.mass
                copy.stiffness = spring.stiffness
                copy.damping = spring.damping
                copy.initialVelocity = spring.initialVelocity
                copy.allowsOverdamping = spring.allowsOverdamping
                animation = copy
            } else {
                animation = CABasicAnimation(keyPath: "position")
            }
            animation.duration = source.duration
            animation.speed = source.speed
            animation.timeOffset = source.timeOffset
            animation.timingFunction = source.timingFunction
            animation.fillMode = source.fillMode
            animation.isRemovedOnCompletion = source.isRemovedOnCompletion
            animation.repeatCount = source.repeatCount
            animation.repeatDuration = source.repeatDuration
            animation.isCumulative = source.isCumulative
            animation.fromValue = NSValue(cgPoint: CGPoint(x: state.from, y: 0))
            animation.toValue = NSValue(cgPoint: CGPoint(x: state.to, y: 0))
            animation.isAdditive = true
            animation.beginTime = title.convertTime(source.beginTime, from: pane)
            title.add(animation, forKey: "contact.paneLeading.\(key)")
        }
        paneAnimations = states
    }

}
