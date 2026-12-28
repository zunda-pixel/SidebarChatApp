#if os(iOS)
import CoreGraphics
import Foundation
import UIKit
import ZeroKitCore
import ZeroKitIOS

public enum ZeroKitChat {
    @MainActor
    public static func makeViewController() -> UIViewController {
        ChatHostViewController()
    }
}

@MainActor
final class ChatHostViewController: UIViewController {
    private let scene = ChatScene()
    private var canvas: ZeroKitIOSCanvasView?
    private var adapter: ChatIOSAdapter?
    private var animationTesting: ChatIOSAnimationTesting?

    override func loadView() {
        let root = ChatIOSRootView()
        root.backgroundColor = .systemBackground
        view = root
        do {
            let canvas = try ZeroKitIOSCanvasView(frame: root.bounds)
            let adapter = ChatIOSAdapter(scene: scene)
            adapter.canvas = canvas
            self.canvas = canvas
            self.adapter = adapter
            scene.isPad = UIDevice.current.userInterfaceIdiom == .pad
            if ProcessInfo.processInfo.environment["ZEROKIT_UI_TESTING"] == "1" {
                // UI tests start at the reference width and leave the saved width unchanged.
                scene.persistWidth = false
                scene.listFraction = 0.42
            } else {
                scene.persistWidth = true
                let saved = UserDefaults.standard.double(forKey: "ZeroKitChatListWidthFraction")
                if saved > 0 { scene.listFraction = CGFloat(saved) }
            }
            canvas.controller = adapter
            canvas.frame = root.bounds
            canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            root.addSubview(canvas)
            root.canvas = canvas
            if let testing = ChatIOSAnimationTesting(scene: scene) {
                animationTesting = testing
                adapter.animationTesting = testing
                testing.attach(canvas: canvas, controller: self)
            }

            scene.onChange = { [weak canvas] in canvas?.requestRender() }
            scene.onFocus = { [weak canvas] field in
                guard let canvas else { return }
                if field != nil {
                    if !canvas.isFirstResponder { _ = canvas.becomeFirstResponder() }
                    canvas.refreshTextInputTraits()
                    canvas.reloadInputViews()
                } else if canvas.isFirstResponder {
                    _ = canvas.resignFirstResponder()
                }
            }
            scene.onCopy = { UIPasteboard.general.string = $0 }
            scene.onPaste = { UIPasteboard.general.string }
            scene.onOpenURL = { UIApplication.shared.open($0) }
            scene.onHaptic = { [weak canvas] in canvas?.triggerImpactHaptic() }
        } catch {
            let label = UILabel(frame: root.bounds)
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            label.textAlignment = .center
            label.numberOfLines = 0
            label.text = "Unable to start Metal rendering: \(error.localizedDescription)"
            root.addSubview(label)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        animationTesting?.appeared(scene: scene)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        animationTesting?.layout()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func keyboardChanged(_ notification: Notification) {
        guard let canvas else { return }
        var overlap: CGFloat = 0
        if notification.name != UIResponder.keyboardWillHideNotification,
           let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            let local = canvas.convert(frame, from: nil)
            let intersection = canvas.bounds.intersection(local)
            if !intersection.isNull && intersection.maxY >= canvas.bounds.maxY - 1 {
                overlap = intersection.height
            }
        }
        scene.keyboardHeight = overlap
        scene.set(\.keyboard, overlap)
        scene.changed()
    }
}

/// Exposes the canvas controls above the text-input view, which UIKit treats as a single text area.
@MainActor
final class ChatIOSRootView: UIView {
    weak var canvas: ZeroKitIOSCanvasView?

    override var accessibilityElements: [Any]? {
        get {
            guard let canvas else { return super.accessibilityElements }
            let elements = canvas.accessibilityElements ?? []
            if canvas.isFirstResponder {
                return elements + [canvas]
            }
            return elements
        }
        set { super.accessibilityElements = newValue }
    }
}

@MainActor
final class ChatIOSAdapter: ZeroKitIOSPageController, ZeroKitIOSMarkedTextInputDelegate {
    let scene: ChatScene
    weak var canvas: ZeroKitIOSCanvasView?
    weak var animationTesting: ChatIOSAnimationTesting?
    private var primary: ObjectIdentifier?
    private var touches: [ObjectIdentifier: CGPoint] = [:]
    private var multiStart: [ObjectIdentifier: CGPoint] = [:]
    private var multiSelecting = false
    private var multiValue = true

    init(scene: ChatScene) {
        self.scene = scene
    }

    private var lastStepTime: CFTimeInterval?
    private var wasAnimating = false

    func step(dt: Float, viewportPt: CGSize, safeArea: UIEdgeInsets, now: CFTimeInterval) -> Bool {
        defer { lastStepTime = now }
        var elapsed = dt
        if let last = lastStepTime, now >= last, now - last <= 0.1 {
            // Remove the canvas's interval clamping while preserving its animation speed.
            let actual = Float(now - last)
            let clamped = max(Float(1.0 / 240.0), min(Float(1.0 / 20.0), actual))
            elapsed = dt * actual / clamped
        }
        scene.animationRecorder?.frameTime = now
        let active = scene.step(dt: elapsed, viewportPt: viewportPt, now: now)
        // Render once more when an animation ends so the settled layout and controls are published.
        let needsFinalFrame = wasAnimating && !active
        wasAnimating = active
        return active || needsFinalFrame
    }

    func buildScene(ctx: RenderContext, viewportPt: CGSize, safeArea: UIEdgeInsets, scale: Float,
                    isLightMode: Bool, activeTouchPt: CGPoint?, pressedID: String?) {
        let slow = canvas?.window?.layer.speed ?? 1
        canvas?.debugTimeScale = slow < 1 ? max(0.01, slow) : 1
        let safeArea = animationTesting.flatMap { $0.referenceLayout ? $0.safeArea : nil } ?? safeArea
        scene.buildScene(ctx: ctx, input: ZeroKitFrameInput(
            viewportPt: viewportPt,
            safeArea: ZeroKitEdgeInsets(top: safeArea.top, leading: safeArea.left,
                                        bottom: safeArea.bottom, trailing: safeArea.right),
            scale: scale, isLightMode: isLightMode, pressedID: pressedID, pointerPt: activeTouchPt
        ))
    }

    func handleTap(id: String, pointPt: CGPoint) {
        if scene.suppressHostTap {
            scene.suppressHostTap = false
            return
        }
        if id == "divider" {
            var underlying: Element?
            for e in scene.elements where e.interactive && e.id != "divider" && e.rect.contains(pointPt) {
                if underlying == nil || e.z >= underlying!.z { underlying = e }
            }
            if let underlying { scene.perform(underlying.id, at: pointPt) }
            return
        }
        scene.perform(id, at: pointPt)
    }

    func handleTouchBegan(id: ObjectIdentifier, pointPt: CGPoint, time: CFTimeInterval) -> Bool {
        touches[id] = pointPt
        if primary == nil {
            primary = id
            return scene.handlePointerDown(pointPt: pointPt, clickCount: 1, modifiers: [])
        }
        if touches.count == 2, scene.section == .chat, scene.popup == nil,
           let first = primary, let p = touches[first],
           isListPoint(p), isListPoint(pointPt) {
            scene.gesture?.kind = .ignored
            scene.listScroll.dragging = false
            scene.pressed = nil
            multiStart = touches
            multiSelecting = true
            multiValue = true
            if !scene.selecting { scene.beginSelection() }
            return true
        }
        return true
    }

    private func isListPoint(_ p: CGPoint) -> Bool {
        guard let e = scene.element(at: p) else { return false }
        return e.id == "list" || e.id.hasPrefix("row:")
    }

    func handleTouchMoved(id: ObjectIdentifier, pointPt: CGPoint, time: CFTimeInterval) {
        touches[id] = pointPt
        if multiSelecting {
            for (tid, p) in touches {
                if let start = multiStart[tid], hypot(p.x - start.x, p.y - start.y) > 8 {
                    for point in [start, p] {
                        if let e = scene.element(at: point), e.id.hasPrefix("row:"),
                           let row = Int(e.id.dropFirst(4)) {
                            scene.applyCheck(row, value: multiValue)
                        }
                    }
                }
            }
            scene.changed()
            return
        }
        if id == primary { scene.handlePointerDrag(pointPt: pointPt) }
    }

    func handleTouchEnded(id: ObjectIdentifier, pointPt: CGPoint, time: CFTimeInterval, cancelled: Bool) {
        touches[id] = nil
        if multiSelecting {
            scene.suppressHostTap = true
            if id == primary {
                scene.handlePointerUp(pointPt: pointPt, cancelled: true)
                primary = nil
            }
            if touches.isEmpty {
                multiSelecting = false
                multiStart.removeAll()
                primary = nil
            }
        } else if id == primary {
            scene.handlePointerUp(pointPt: pointPt, cancelled: cancelled)
            primary = nil
        }
        // The canvas dispatches its tap synchronously after this callback.
        DispatchQueue.main.async { [weak self] in
            self?.scene.suppressHostTap = false
        }
    }

    func handleKeyDown(_ event: KeyEvent) -> Bool { scene.handleKeyDown(event) }
    var modalMinZOrder: Int? { scene.modalMinZOrder }

    func handleAccessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        let page = Float(max(120, scene.viewport.height * 0.7))
        switch direction {
        case .up, .next:
            return scene.handleAccessibilityScroll(deltaX: 0, deltaY: page, viewportPt: scene.viewport)
        case .down, .previous:
            return scene.handleAccessibilityScroll(deltaX: 0, deltaY: -page, viewportPt: scene.viewport)
        default:
            return false
        }
    }

    func handleAccessibilityIncrement(id: String) { scene.handleAccessibilityIncrement(id: id) }
    func handleAccessibilityDecrement(id: String) { scene.handleAccessibilityDecrement(id: id) }

    func accessibilityCustomActions(for actionID: String) -> [(name: String, handler: () -> Bool)] {
        if actionID.hasPrefix("message:"), let mid = Int(actionID.dropFirst(8)), let cid = scene.selected {
            return [
                ("Copy", { [weak self] in
                    guard let self, let m = self.scene.conversation(cid)?.messages.first(where: { $0.id == mid }) else { return false }
                    self.scene.onCopy?(m.text)
                    return true
                }),
                ("Delete", { [weak self] in
                    self?.scene.deleteMessage(mid, from: cid)
                    return true
                })
            ]
        }
        if actionID.hasPrefix("row:"), let cid = Int(actionID.dropFirst(4)) {
            return [("Delete", { [weak self] in
                guard let self else { return false }
                self.scene.showPopup(.confirmDeletion([cid]), anchor: self.scene.elementRect(actionID))
                return true
            })]
        }
        return []
    }

    // MARK: Native text input

    var textInputDelegate: ZeroKitIOSTextInputDelegate? {
        scene.focused == nil ? nil : self
    }

    var hasText: Bool { !currentText.isEmpty }
    var currentText: String { scene.focused.map { scene.editor($0).text } ?? "" }

    var returnKeyType: UIReturnKeyType {
        switch scene.focused {
        case .search: return .search
        case .contactName: return .done
        default: return .default
        }
    }

    func insertText(_ text: String) {
        guard let f = scene.focused else { return }
        scene.insert(text, into: f)
    }

    func deleteBackward() {
        guard let f = scene.focused else { return }
        scene.edit(f) { $0.perform(.deleteBackward) }
        scene.editorManualScroll.removeAll()
        scene.textChanged()
    }

    func handleReturnKey() {
        guard let f = scene.focused else { return }
        switch f {
        case .composer: insertText("\n")
        case .search: scene.blur()
        case .contactName: scene.perform("contactSave", at: .zero)
        }
    }

    private func range(_ r: NSRange) -> Range<Int> {
        let length = (currentText as NSString).length
        guard r.location != NSNotFound else { return length..<length }
        let lo = min(max(0, r.location), length)
        let hi = min(length, lo + max(0, r.length))
        return lo..<hi
    }

    var selectedRangeUTF16: NSRange {
        get {
            guard let f = scene.focused else { return NSRange(location: 0, length: 0) }
            let s = scene.editor(f).selectionUTF16
            return NSRange(location: s.lowerBound, length: s.count)
        }
        set {
            guard let f = scene.focused else { return }
            let r = range(newValue)
            scene.edit(f) { $0.setSelection(utf16Range: r) }
            scene.changed()
        }
    }

    var markedRangeUTF16: NSRange? {
        guard let f = scene.focused, let m = scene.editor(f).markedRangeUTF16 else { return nil }
        return NSRange(location: m.lowerBound, length: m.count)
    }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        guard let f = scene.focused else { return }
        let lo = selectedRange.location == NSNotFound ? 0 : max(0, selectedRange.location)
        let hi = lo + max(0, selectedRange.length)
        scene.edit(f) { $0.setMarkedText(markedText ?? "", selectedRangeRelative: lo..<hi) }
        scene.editorManualScroll.removeAll()
        scene.textChanged()
    }

    func unmarkText() {
        guard let f = scene.focused else { return }
        scene.edit(f) { $0.unmarkText() }
        scene.changed()
    }

    func replaceUTF16Range(_ r: NSRange, withText text: String) {
        guard let f = scene.focused else { return }
        let target = range(r)
        scene.edit(f) { $0.insertText(text, replacementRangeUTF16: target) }
        scene.editorManualScroll.removeAll()
        scene.textChanged()
    }

    func caretRectInViewPt(forUTF16Offset offset: Int) -> CGRect {
        guard let f = scene.focused, let p = scene.editors[scene.fieldKey(f)], let atlas = scene.atlas else { return .zero }
        let c = p.layout.caretPoint(forUTF16: offset, atlas: atlas)
        return CGRect(x: p.origin.x + CGFloat(c.xPt), y: p.origin.y + CGFloat(c.yPt),
                      width: 1.5, height: CGFloat(p.layout.lineHeightPt))
    }

    func closestUTF16Offset(toViewPt pointPt: CGPoint) -> Int {
        guard let f = scene.focused, let p = scene.editors[scene.fieldKey(f)], let atlas = scene.atlas else { return 0 }
        return p.layout.utf16Offset(atLocalPoint: CGPoint(x: pointPt.x - p.origin.x, y: pointPt.y - p.origin.y), atlas: atlas)
    }
}
#endif
