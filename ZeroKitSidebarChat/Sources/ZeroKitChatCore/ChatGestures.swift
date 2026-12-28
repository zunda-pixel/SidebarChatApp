import CoreGraphics
import Foundation
import QuartzCore
import ZeroKitCore

@MainActor
extension ChatScene {
    func element(at point: CGPoint) -> Element? {
        var best: Element?
        let minimum = modalMinZOrder ?? Int.min
        for e in elements where e.interactive && e.z >= minimum && e.rect.contains(point) {
            if best == nil || e.z >= best!.z { best = e }
        }
        return best
    }

    func scrollTarget(for id: String?, at point: CGPoint) -> String? {
        guard let id else { return nil }
        if id == "search" || id == "composer" || id == "contactName" { return id }
        if id == "contact" || id.hasPrefix("contact") || id == "call" || id == "video" || id == "mail"
            || id.hasPrefix("call:") || id.hasPrefix("mail:") || id == "showContacts" {
            return "contact"
        }
        if section == .home {
            return homeDetail == nil ? "home" : nil
        }
        if id == "list" || id.hasPrefix("row:") || id.hasPrefix("swipeDelete:") { return "list" }
        if id == "messages" || id.hasPrefix("message:") { return "messages" }
        return nil
    }

    func withScroll(_ id: String, _ body: (inout Scroll) -> Void) {
        switch id {
        case "list": body(&listScroll)
        case "home": body(&homeScroll)
        case "contact": body(&contactScroll)
        case "messages":
            if let i = index(displayed) {
                body(&conversations[i].scroll)
                updateReadingPosition(i)
            }
        default: break
        }
    }

    func readScroll(_ id: String) -> Scroll? {
        switch id {
        case "list": return listScroll
        case "home": return homeScroll
        case "contact": return contactScroll
        case "messages": return conversation(displayed)?.scroll
        default: return nil
        }
    }

    public func handlePointerDown(pointPt p: CGPoint, clickCount: Int, modifiers: KeyModifiers) -> Bool {
        suppressHostTap = false
        let hit = element(at: p)
        var g = Gesture(start: p, last: p)
        g.hit = hit?.id
        g.lastMoveTime = CACurrentMediaTime()
        pressed = hit?.id

        if popup != nil {
            gesture = g
            return true
        }

        if let dividerX, abs(p.x - dividerX) <= 22, !overlaySidebarOpen,
           hit?.z ?? 0 < 60 {
            g.kind = .pending
            g.scrollID = "divider"
            g.initial = listRect.width
        } else {
            g.scrollID = scrollTarget(for: hit?.id, at: p)
        }

        if let s = g.scrollID, let scroll = readScroll(s) {
            if abs(scroll.velocity) > 80 {
                g.stoppedFling = true
            }
            withScroll(s) { scroll in
                scroll.velocity = 0
            }
        }
        gesture = g
        changed()
        return true
    }

    public func handlePointerDrag(pointPt p: CGPoint) {
        guard var g = gesture else { return }
        let now = CACurrentMediaTime()
        let dx = p.x - g.start.x
        let dy = p.y - g.start.y
        let deltaX = p.x - g.last.x
        let deltaY = p.y - g.last.y

        if g.kind == .pending {
            guard hypot(dx, dy) > 8 else { return }
            pressed = nil
            if popup != nil {
                g.kind = .ignored
            } else if g.scrollID == "divider" {
                if abs(dx) > abs(dy) {
                    g.kind = .divider
                    dividerDragging = true
                    dividerDragWidth = listRect.width
                    g.initial = listRect.width
                    dividerReturn.snap(0)
                } else {
                    // Vertical drags beside the divider scroll the pane under the finger.
                    g.scrollID = g.start.x < (dividerX ?? 0) ? "list" : "messages"
                    g.kind = .scroll
                }
            } else if abs(dx) > abs(dy) {
                if g.start.x < 24 + safe.leading && usesSidebar && !sidebarOpen && section == .chat {
                    g.kind = .overlaySidebar
                } else if g.start.x < 28 + safe.leading && dx > 0 &&
                            ((section == .home && homeDetail != nil) || (section == .chat && (meetingOpen || (!isSplit && selected != nil)))) {
                    g.kind = .back
                } else if g.scrollID == "messages" && dx < 0 {
                    g.kind = .timestamp
                } else if g.scrollID == "list", let id = g.hit, id.hasPrefix("row:"), !selecting {
                    g.kind = .rowSwipe
                    let row = Int(id.dropFirst(4))
                    if swipedRow != row {
                        swipedRow = row
                        rowSwipe.snap(0)
                    }
                    g.initial = rowSwipe.value
                } else if !isSplit && dx > 0 && g.scrollID == "messages" && !meetingOpen {
                    g.kind = .ignored
                } else {
                    g.kind = .ignored
                }
            } else if selecting, let id = g.hit, id.hasPrefix("row:"),
                      g.start.x < max(listRect.minX, safe.leading) + 68,
                      let row = Int(id.dropFirst(4)) {
                g.kind = .checkDrag
                g.checkValue = !checked.contains(row)
                applyCheck(row, value: g.checkValue)
            } else if g.scrollID == "composer" {
                g.kind = .editorScroll
            } else if let s = g.scrollID, readScroll(s) != nil {
                g.kind = .scroll
            } else {
                g.kind = .ignored
            }

            if g.kind == .scroll, let s = g.scrollID {
                withScroll(s) { $0.dragging = true }
                if focused != nil && (s == "messages" || s == "list") { blur() }
            }
        }

        switch g.kind {
        case .scroll:
            if let s = g.scrollID {
                let movement = s == "messages" ? deltaY : -deltaY
                withScroll(s) { $0.drag(by: movement) }
                let elapsed = max(1.0 / 240.0, now - g.lastMoveTime)
                let instant = movement / CGFloat(elapsed)
                g.velocity = g.velocity * 0.35 + instant * 0.65
                if s == "list" || s == "home" {
                    if deltaY < -1 { set(\.tabMinimize, 1) }
                    else if deltaY > 1 { set(\.tabMinimize, 0) }
                }
            }
        case .divider:
            let available = viewport.width - sidebarWidth * sidebar.value
            let (lo, hi) = listLimits(available: available)
            let proposed = g.initial + dx
            if proposed < lo {
                let d = (lo - proposed) * 0.55
                dividerDragWidth = lo - d / (1 + d / 320)
            } else if proposed > hi {
                let d = (proposed - hi) * 0.55
                dividerDragWidth = hi + d / (1 + d / 320)
            } else {
                dividerDragWidth = proposed
            }
        case .timestamp:
            timestamps.snap(clamp(-dx / 72, 0, 1))
        case .rowSwipe:
            let value = g.initial + dx
            rowSwipe.snap(value > 0 ? value * 0.2 : max(-140, value))
        case .back:
            if section == .chat && !meetingOpen && !isSplit {
                detail.snap(clamp(1 - dx / max(1, viewport.width), 0, 1))
            }
        case .checkDrag:
            if let e = element(at: p), e.id.hasPrefix("row:"), let row = Int(e.id.dropFirst(4)) {
                applyCheck(row, value: g.checkValue)
            }
        case .editorScroll:
            if let placement = editors["composer"] {
                let current = editorManualScroll["composer"] ?? max(0, -0)
                var initial = current
                if editorManualScroll["composer"] == nil {
                    initial = max(0, placement.clip.minY - placement.origin.y)
                }
                let maximum = max(0, CGFloat(placement.layout.totalHeightPt) - placement.clip.height)
                editorManualScroll["composer"] = clamp(initial - deltaY, 0, maximum)
            }
        default: break
        }

        g.last = p
        g.lastMoveTime = now
        gesture = g
        changed()
    }

    public func handlePointerUp(pointPt p: CGPoint, cancelled: Bool) {
        guard let g = gesture else { return }
        gesture = nil
        pressed = nil

        switch g.kind {
        case .pending:
            if cancelled || g.stoppedFling {
                suppressHostTap = true
            }
        case .scroll:
            if let s = g.scrollID {
                let recent = CACurrentMediaTime() - g.lastMoveTime < 0.1
                withScroll(s) {
                    $0.dragging = false
                    $0.velocity = cancelled || !recent || reduceMotion ? 0 : clamp(g.velocity, -4000, 4000)
                }
            }
            suppressHostTap = true
        case .divider:
            dividerDragging = false
            let available = viewport.width - sidebarWidth * sidebar.value
            let (lo, hi) = listLimits(available: available)
            let final = clamp(dividerDragWidth, lo, hi)
            listFraction = final / max(1, available)
            if persistWidth { UserDefaults.standard.set(Double(listFraction), forKey: "ZeroKitChatListWidthFraction") }
            dividerReturn.snap(dividerDragWidth)
            set(\.dividerReturn, final)
            if reduceMotion { dividerReturn.snap(final) }
            suppressHostTap = true
        case .timestamp:
            set(\.timestamps, 0)
            suppressHostTap = true
        case .rowSwipe:
            set(\.rowSwipe, !cancelled && rowSwipe.value < -40 ? -84 : 0)
            suppressHostTap = true
        case .back:
            let distance = p.x - g.start.x
            if !cancelled && distance > min(120, viewport.width * 0.3) {
                back()
            } else if section == .chat && !meetingOpen && !isSplit {
                set(\.detail, 1)
            }
            suppressHostTap = true
        case .overlaySidebar:
            if !cancelled && p.x - g.start.x > 40 {
                overlaySidebarOpen = true
                set(\.overlaySidebar, 1)
            }
            suppressHostTap = true
        case .checkDrag, .editorScroll, .ignored:
            suppressHostTap = true
        }
        changed()
    }

    func applyCheck(_ id: Int, value: Bool) {
        if value { checked.insert(id) } else { checked.remove(id) }
    }

    func longPress() {
        guard var g = gesture, let id = g.hit else { return }
        if popup != nil { return }
        if id.hasPrefix("message:"), let mid = Int(id.dropFirst(8)), let cid = selected {
            showPopup(.message(conversation: cid, message: mid), anchor: messageRects[mid] ?? elementRect(id))
        } else if id.hasPrefix("row:"), !selecting, let cid = Int(id.dropFirst(4)) {
            showPopup(.conversation(cid), anchor: elementRect(id))
        } else if id == "composer" || id == "search" || id == "contactName" {
            let field: InputField?
            if id == "search" { field = .search }
            else if id == "composer" { field = selected.map { .composer($0) } }
            else { field = selected.map { .contactName($0) } }
            guard let field else { return }
            if focused != field { focus(field) }
            showPopup(.editInput, anchor: elementRect(id))
        } else {
            return
        }
        onHaptic?()
        g.kind = .ignored
        gesture = g
        pressed = nil
        suppressHostTap = true
    }

    public func handleScroll(deltaX: Float, deltaY: Float, isGestureActive: Bool, isGestureEnded: Bool,
                             isMomentum: Bool, isDiscrete: Bool, viewportPt: CGSize) {
        let id = section == .home ? "home" : (contactOpen ? "contact" : (selected != nil ? "messages" : "list"))
        let d = CGFloat(deltaY)
        withScroll(id) { s in
            s.offset = clamp(s.offset + (id == "messages" ? -d : d), 0, s.maximum)
            s.indicator = 1.2
        }
        changed()
    }

    public func handleAccessibilityScroll(deltaX: Float, deltaY: Float, viewportPt: CGSize) -> Bool {
        let id: String
        if contactOpen { id = "contact" }
        else if section == .home { id = "home" }
        else if selected != nil && !meetingOpen { id = "messages" }
        else { id = "list" }
        guard let before = readScroll(id) else { return false }
        withScroll(id) { s in
            let d = CGFloat(deltaY)
            s.offset = clamp(s.offset + (id == "messages" ? -d : d), 0, s.maximum)
            s.indicator = 1.2
        }
        changed()
        return readScroll(id)?.offset != before.offset
    }

    func resizeList(by amount: CGFloat) {
        guard isSplit else { return }
        let available = viewport.width - sidebarWidth * sidebar.value
        let (lo, hi) = listLimits(available: available)
        let current = preferredListWidth(available: available)
        listFraction = clamp(current + amount, lo, hi) / max(1, available)
        if persistWidth { UserDefaults.standard.set(Double(listFraction), forKey: "ZeroKitChatListWidthFraction") }
        changed()
    }

    public func handleAccessibilityIncrement(id: String) {
        if id == "divider" { resizeList(by: 20) }
    }

    public func handleAccessibilityDecrement(id: String) {
        if id == "divider" { resizeList(by: -20) }
    }

    public func handleKeyDown(_ event: KeyEvent) -> Bool {
        if event.keyCode == 53 {
            if popup != nil { dismissPopup(); return true }
            if focused != nil { blur(); return true }
            if contactOpen || meetingOpen || homeDetail != nil { back(); return true }
        }
        guard let f = focused else { return false }
        if event.modifiers.contains(.command) {
            switch event.charactersIgnoringModifiers.lowercased() {
            case "a": edit(f) { $0.perform(.selectAll) }
            case "z":
                edit(f) { _ = event.modifiers.contains(.shift) ? $0.redo() : $0.undo() }
            case "c":
                let e = editor(f)
                if !e.selectedText.isEmpty { onCopy?(e.selectedText) }
            case "v":
                if let value = onPaste?() { insert(value, into: f) }
            default:
                if event.keyCode == 36 && f != .search {
                    send()
                    return true
                }
                return false
            }
            changed()
            return true
        }
        let shift = event.modifiers.contains(.shift)
        switch event.keyCode {
        case 123: edit(f) { $0.perform(shift ? .moveLeftAndModifySelection : .moveLeft) }
        case 124: edit(f) { $0.perform(shift ? .moveRightAndModifySelection : .moveRight) }
        case 125, 126:
            let placement = editors[fieldKey(f)]
            edit(f) { $0.perform(event.keyCode == 126 ? .moveUp : .moveDown, layout: placement?.layout, atlas: atlas) }
        default: return false
        }
        editorManualScroll.removeAll()
        changed()
        return true
    }

    func insert(_ value: String, into f: InputField) {
        edit(f) { e in
            var value = value
            if f == .search || isContactName(f) {
                value = value.replacingOccurrences(of: "\n", with: " ")
            }
            e.insertText(value)
        }
        editorManualScroll.removeAll()
        textChanged()
    }

    func isContactName(_ f: InputField) -> Bool {
        if case .contactName = f { return true }
        return false
    }
}
