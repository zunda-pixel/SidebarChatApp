import CoreGraphics
import Foundation
import QuartzCore
import ZeroKitCore

enum AppSection { case home, chat }
enum LayoutMode { case compact, split }
enum SearchScope { case userName, messages }
enum InputField: Equatable { case search, composer(Int), contactName(Int) }

enum Popup: Equatable {
    case message(conversation: Int, message: Int)
    case conversation(Int)
    case confirmDeletion([Int])
    case editInput
}

struct Element {
    var id: String
    var rect: CGRect
    var z: Int
    var interactive: Bool
}

enum GestureKind {
    case pending, ignored, scroll, divider, timestamp, rowSwipe, back, overlaySidebar, checkDrag, editorScroll
}

struct Gesture {
    var start: CGPoint
    var last: CGPoint
    var elapsed: CGFloat = 0
    var kind: GestureKind = .pending
    var hit: String?
    var scrollID: String?
    var velocity: CGFloat = 0
    var lastMoveTime: TimeInterval = 0
    var initial: CGFloat = 0
    var checkValue = true
    var stoppedFling = false
}

struct EditorPlacement {
    var layout: TextEditorLayout
    var origin: CGPoint
    var clip: CGRect
}

struct MessagePlacement {
    var message: Message
    var lines: [String]
    var width: CGFloat
    var height: CGFloat
}

struct MeasureKey: Hashable {
    var id: Int
    var width: Int
    var font: Int
}

@MainActor
public final class ChatScene: ZeroKitSceneController {
    var conversations = Samples.conversations()
    var nextMessageID = 100_000
    var section: AppSection = .home
    var selected: Int?
    var displayed: Int?
    var expanded = false
    var contactOpen = false
    var meetingOpen = false
    var sidebarOpen = true
    var overlaySidebarOpen = false
    var selecting = false
    var checked: Set<Int> = []
    var homeItems = Array(1...20)
    var homeDetail: Int?
    var homeDisplayed: Int?
    var homeSource = CGRect.zero

    var viewport = CGSize(width: 1024, height: 768)
    var safe = ZeroKitEdgeInsets.zero
    var isPad = false
    var mode: LayoutMode?
    var keyboardHeight: CGFloat = 0
    var reduceMotion = false
    var fontScale: CGFloat = 1

    var sidebar = Spring(1)
    var overlaySidebar = Spring(0)
    var detail = Spring(0)
    var expansion = Spring(0)
    var contact = Spring(0)
    var meeting = Spring(0)
    var homePush = Spring(0)
    var selection = Spring(0)
    var timestamps = Spring(0)
    var rowSwipe = Spring(0)
    var swipedRow: Int?
    var popupAnimation = Spring(0)
    var searchFocus = Spring(0)
    var keyboard = Spring(0)
    var tabMinimize = Spring(0)
    var dividerReturn = Spring(0)
    var dividerDragging = false
    var dividerDragWidth: CGFloat = 0
    var listFraction: CGFloat = 0.42

    var listScroll = Scroll()
    var homeScroll = Scroll()
    var contactScroll = Scroll()
    var search = TextEditorState()
    var scope: SearchScope = .userName
    var compactSearchVisible = false
    var focused: InputField?
    var contactEditor = TextEditorState()

    var popup: Popup?
    var displayedPopup: Popup?
    var drawingDismissedPopup = false
    var popupAnchor = CGRect.zero
    var deletionAnchor = CGRect.zero

    var elements: [Element] = []
    var clipStack: [CGRect] = []
    var gesture: Gesture?
    var suppressHostTap = false
    var secondaryTouches: Set<Int> = []

    var listRect = CGRect.zero
    var detailRect = CGRect.zero
    var contactRect = CGRect.zero
    var sidebarRect = CGRect.zero
    var composerRect = CGRect.zero
    var messagePaneWidth: CGFloat = 400
    var dividerX: CGFloat?
    var editors: [String: EditorPlacement] = [:]
    var editorManualScroll: [String: CGFloat] = [:]
    var messageRects: [Int: CGRect] = [:]
    var measurements: [MeasureKey: MessagePlacement] = [:]
    var atlas: GlyphAtlas?

    var animationRecorder: ChatAnimationRecorder?
    var openingDriver: ChatOpeningDriver?
    var pendingOpeningDriver: ChatOpeningDriver.Mode?
    var historyBottomAnchor: Int?
    var bubbleResize: BubbleResize?
    var lastPlacements: [MessagePlacement] = []
    var lastPlacementConversation: Int?

    var onChange: (() -> Void)?
    var onFocus: ((InputField?) -> Void)?
    var onCopy: ((String) -> Void)?
    var onPaste: (() -> String?)?
    var onOpenURL: ((URL) -> Void)?
    var onHaptic: (() -> Void)?
    var persistWidth = false

    var deferredPromotedSearch: (() -> Void)?
    var ctx: RenderContext!
    var palette = Palette(light: true)
    var pressed: String?

    public init() {}

    var isSplit: Bool { mode == .split }
    var usesSidebar: Bool {
        isPad ? viewport.width >= 600 : (viewport.width >= 600 && viewport.width > viewport.height)
    }
    var portraitPad: Bool { isPad && viewport.height > viewport.width }
    var sidebarWidth: CGFloat { isPad ? 280 : min(280, max(220, viewport.width * 0.29)) }
    var top: CGFloat { safe.top + 12 }
    var headerCenter: CGFloat { top + 24 }
    var left: CGFloat { safe.leading }
    var right: CGFloat { viewport.width - safe.trailing }
    var bottomGap: CGFloat { max(28, safe.bottom > 0 ? safe.bottom - 6 : 28) }

    func index(_ id: Int?) -> Int? {
        guard let id else { return nil }
        return conversations.firstIndex { $0.id == id }
    }

    func conversation(_ id: Int?) -> Conversation? {
        index(id).map { conversations[$0] }
    }

    func changed() { onChange?() }

    func set(_ key: ReferenceWritableKeyPath<ChatScene, Spring>, _ value: CGFloat) {
        if reduceMotion {
            self[keyPath: key].snap(value)
        } else {
            self[keyPath: key].target = value
        }
    }

    func configure(size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let wasPortraitPad = portraitPad
        viewport = size
        if mode != nil && !wasPortraitPad && portraitPad && sidebarOpen && section == .chat && selected != nil {
            // Preserve the open conversation by hiding the sidebar in portrait.
            sidebarOpen = false
            sidebar.snap(0)
        }
        let next: LayoutMode = (isPad && size.width >= 600) || (!isPad && size.width >= 600 && size.width > size.height)
            ? .split : .compact
        if mode != next {
            let first = mode == nil
            mode = next
            if next == .split {
                sidebarOpen = first || (selected == nil && !selecting) || (isPad && sidebarOpen)
                sidebar.snap(sidebarOpen ? 1 : 0)
                if portraitPad && sidebarOpen && !first {
                    clearConversationForPortraitSidebar()
                }
            } else {
                overlaySidebarOpen = false
                overlaySidebar.snap(0)
            }
            let detailTarget: CGFloat = selected != nil || (selecting && next == .split) ? 1 : 0
            if !first && detail.isActive && detail.target == detailTarget && !reduceMotion {
                // Continue an interrupted opening or closing from its current position.
                detail.target = detailTarget
            } else {
                detail.snap(detailTarget)
            }
            expansion.snap(expanded ? 1 : 0)
            contact.snap(contactOpen ? 1 : 0)
            bubbleResize = nil
            if !first { animationRecorder?.recordRotationState() }
        }
    }

    func clearConversationForPortraitSidebar() {
        selected = nil
        expanded = false
        contactOpen = false
        meetingOpen = false
        set(\.detail, selecting ? 1 : 0)
        set(\.expansion, 0)
        set(\.contact, 0)
        set(\.meeting, 0)
        blur()
    }

    // MARK: Navigation

    func openConversation(_ id: Int) {
        guard let i = index(id) else { return }
        if selecting {
            toggleChecked(id)
            return
        }
        if swipedRow != nil {
            closeRowSwipe()
            return
        }
        if isSplit && selected == id {
            closeConversation(showSidebar: true)
            return
        }
        blur()
        popup = nil
        let wasSelected = selected != nil
        let wasSidebarOpen = sidebarOpen
        selected = id
        displayed = id
        expanded = false
        contactOpen = false
        meetingOpen = false
        historyBottomAnchor = nil
        bubbleResize = nil
        contact.snap(0)
        meeting.snap(0)
        expansion.snap(0)
        conversations[i].scroll = Scroll()
        conversations[i].reading = .latest
        set(\.detail, 1)
        overlaySidebarOpen = false
        set(\.overlaySidebar, 0)
        if isSplit {
            let keep = isPad && !portraitPad && viewport.width - sidebarWidth >= 800
            if !keep {
                sidebarOpen = false
                set(\.sidebar, 0)
            }
        }
        if !wasSelected {
            if wasSidebarOpen && !sidebarOpen {
                animationRecorder?.begin("transition.sidebar", ["opening": "false"])
            } else {
                animationRecorder?.begin("transition.open", ["conversation": conversations[i].name])
            }
            animationRecorder?.openingStarted()
        }
        changed()
    }

    func closeConversation(showSidebar: Bool = false) {
        blur()
        openingDriver = nil
        bubbleResize = nil
        historyBottomAnchor = nil
        selected = nil
        expanded = false
        contactOpen = false
        meetingOpen = false
        popup = nil
        set(\.detail, 0)
        set(\.expansion, 0)
        set(\.contact, 0)
        set(\.meeting, 0)
        if showSidebar && usesSidebar {
            sidebarOpen = true
            set(\.sidebar, 1)
            animationRecorder?.begin("transition.sidebar", ["opening": "true"])
        }
        changed()
    }

    func toggleSidebar() {
        if overlaySidebarOpen {
            overlaySidebarOpen = false
            set(\.overlaySidebar, 0)
            changed()
            return
        }
        blur()
        if isPad && !portraitPad && section == .chat && contactOpen {
            sidebarOpen = true
        } else {
            sidebarOpen.toggle()
        }
        set(\.sidebar, sidebarOpen ? 1 : 0)
        if sidebarOpen {
            if isPad {
                if section == .chat && !portraitPad {
                    contactOpen = false
                    set(\.contact, 0)
                }
                if portraitPad && section == .chat {
                    clearConversationForPortraitSidebar()
                }
            } else if section == .chat {
                if selecting {
                    selecting = false
                    checked.removeAll()
                    set(\.selection, 0)
                }
                closeConversation(showSidebar: true)
            }
        }
        changed()
    }

    func showSection(_ next: AppSection) {
        blur()
        popup = nil
        section = next
        if next == .chat && portraitPad && isSplit && sidebarOpen && selected != nil {
            clearConversationForPortraitSidebar()
        }
        overlaySidebarOpen = false
        set(\.overlaySidebar, 0)
        tabMinimize.snap(0)
        changed()
    }

    func toggleExpanded() {
        guard selected != nil else { return }
        beginBubbleResize()
        expanded.toggle()
        set(\.expansion, expanded ? 1 : 0)
        animationRecorder?.begin("transition.detailSize", ["expanded": "\(expanded)"])
        changed()
    }

    func toggleContact() {
        guard selected != nil else { return }
        blur()
        bubbleResize = nil
        contactOpen.toggle()
        if contactOpen { contactScroll = Scroll() }
        set(\.contact, contactOpen ? 1 : 0)
        animationRecorder?.begin("transition.contact")
        changed()
    }

    func back() {
        if popup != nil {
            dismissPopup()
        } else if section == .home {
            homeDetail = nil
            set(\.homePush, 0)
        } else if meetingOpen {
            meetingOpen = false
            set(\.meeting, 0)
        } else if contactOpen {
            toggleContact()
        } else {
            closeConversation()
        }
        changed()
    }

    // MARK: Selection and editing

    func beginSelection() {
        blur()
        closeRowSwipe()
        selecting = true
        checked.removeAll()
        contactOpen = false
        meetingOpen = false
        expanded = false
        set(\.contact, 0)
        set(\.meeting, 0)
        set(\.expansion, 0)
        set(\.selection, 1)
        if isSplit {
            if !isPad || portraitPad || viewport.width - sidebarWidth < 800 {
                sidebarOpen = false
                set(\.sidebar, 0)
            }
            set(\.detail, 1)
        }
        changed()
    }

    func endSelection() {
        selecting = false
        checked.removeAll()
        set(\.selection, 0)
        if isSplit { set(\.detail, selected == nil ? 0 : 1) }
        changed()
    }

    func toggleChecked(_ id: Int) {
        if checked.contains(id) { checked.remove(id) } else { checked.insert(id) }
        changed()
    }

    func focus(_ field: InputField) {
        if let old = focused, old != field { unmark(old) }
        focused = field
        set(\.searchFocus, field == .search ? 1 : 0)
        onFocus?(field)
        changed()
    }

    func blur() {
        guard let old = focused else { return }
        unmark(old)
        focused = nil
        set(\.searchFocus, 0)
        onFocus?(nil)
        changed()
    }

    func unmark(_ field: InputField) {
        if field == .search {
            search.unmarkText()
        } else {
            edit(field) { $0.unmarkText() }
        }
    }

    func editor(_ field: InputField) -> TextEditorState {
        switch field {
        case .search: return search
        case .composer(let id): return conversation(id)?.draft ?? TextEditorState()
        case .contactName: return contactEditor
        }
    }

    func edit(_ field: InputField, _ body: (inout TextEditorState) -> Void) {
        switch field {
        case .search:
            body(&search)
            listScroll = Scroll()
        case .composer(let id):
            if let i = index(id) { body(&conversations[i].draft) }
        case .contactName:
            body(&contactEditor)
        }
    }

    func textChanged() {
        if focused == .search { listScroll = Scroll() }
        changed()
    }

    func canSend(_ id: Int) -> Bool {
        !(conversation(id)?.draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    func send() {
        guard let i = index(selected), canSend(conversations[i].id) else { return }
        conversations[i].draft.unmarkText()
        let text = conversations[i].draft.text
        nextMessageID += 1
        let message = Message(id: nextMessageID, text: text, outgoing: true, sentAt: Date())
        let previousLatest = conversations[i].reading
        conversations[i].messages.append(message)
        animationRecorder?.event("message.send")
        conversations[i].draft = TextEditorState()
        conversations[i].reading = .latest
        conversations[i].scroll = Scroll()
        if !reduceMotion {
            let width = max(120, messagePaneWidth)
            let measured = measure(message, paneWidth: width)
            var shift = conversations[i].sendShift
            switch previousLatest {
            case .latest:
                shift.value += measured.height + 12
            default:
                shift.snap(0)
            }
            shift.target = 0
            conversations[i].sendShift = shift
            var flight = Spring(0)
            flight.target = 1
            conversations[i].sending[message.id] = flight
            conversations[i].sendSources[message.id] = composerRect
        }
        changed()
    }

    func deleteMessage(_ messageID: Int, from id: Int) {
        guard let i = index(id), let m = conversations[i].messages.firstIndex(where: { $0.id == messageID }) else { return }
        conversations[i].messages[m].deleted = true
        conversations[i].sending[messageID] = nil
        conversations[i].sendSources[messageID] = nil
        if reduceMotion {
            conversations[i].messages.remove(at: m)
        } else {
            conversations[i].messages[m].removal.target = 1
        }
        changed()
    }

    func deleteConversations(_ ids: [Int]) {
        let setIDs = Set(ids)
        conversations.removeAll { setIDs.contains($0.id) }
        checked.subtract(setIDs)
        if let selected, setIDs.contains(selected) {
            self.selected = nil
            displayed = nil
            contactOpen = false
            meetingOpen = false
            expanded = false
            contact.snap(0)
            meeting.snap(0)
            expansion.snap(0)
            if !selecting || !isSplit { set(\.detail, 0) }
        } else if let displayed, setIDs.contains(displayed) {
            self.displayed = nil
        }
        if case .composer(let id) = focused, setIDs.contains(id) { blur() }
        swipedRow = nil
        rowSwipe.snap(0)
        changed()
    }

    func showPopup(_ p: Popup, anchor: CGRect) {
        popup = p
        displayedPopup = p
        popupAnchor = anchor
        if case .confirmDeletion = p { deletionAnchor = anchor }
        popupAnimation.snap(reduceMotion ? 1 : 0)
        set(\.popupAnimation, 1)
        changed()
    }

    func dismissPopup() {
        popup = nil
        set(\.popupAnimation, 0)
        changed()
    }

    func closeRowSwipe() {
        set(\.rowSwipe, 0)
    }

    var query: String { search.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    func searchResults() -> [(conversation: Conversation, preview: String)] {
        let q = query
        return conversations.compactMap { c in
            if q.isEmpty { return (c, c.latest) }
            switch scope {
            case .userName:
                return c.name.localizedStandardContains(q) ? (c, c.latest) : nil
            case .messages:
                guard let m = c.messages.last(where: { !$0.deleted && $0.text.localizedStandardContains(q) }) else { return nil }
                return (c, m.text)
            }
        }
    }

    // MARK: Actions

    public func handleAction(id: String, pointPt: CGPoint, modifiers: KeyModifiers, clickCount: Int) {
        perform(id, at: pointPt)
    }

    func perform(_ id: String, at point: CGPoint) {
        defer { changed() }
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts[0]
        let arg = parts.count > 1 ? parts[1] : ""
        let number = Int(arg)

        if id == "popup.dismiss" {
            dismissPopup()
            return
        }
        if kind == "popup" {
            performPopup(arg)
            return
        }
        if popup != nil { return }

        if swipedRow != nil && kind != "swipeDelete" {
            closeRowSwipe()
            if kind == "row" || kind == "list" { return }
        }

        switch kind {
        case "sidebar": toggleSidebar()
        case "nav":
            showSection(arg == "home" ? .home : .chat)
        case "row":
            if let number { openConversation(number) }
        case "swipeDelete":
            if let number { showPopup(.confirmDeletion([number]), anchor: elementRect(id)) }
        case "select": beginSelection()
        case "done": endSelection()
        case "trash":
            if !checked.isEmpty {
                let ids = conversations.map(\.id).filter { checked.contains($0) }
                showPopup(.confirmDeletion(ids), anchor: elementRect(id))
            }
        case "search":
            focus(.search)
            placeCaret(.search, at: point)
        case "searchClear":
            search = TextEditorState()
            listScroll = Scroll()
        case "searchClose":
            blur()
            if !isSplit && query.isEmpty { compactSearchVisible = false }
        case "scope":
            scope = arg == "messages" ? .messages : .userName
            listScroll = Scroll()
        case "title": toggleContact()
        case "expand": toggleExpanded()
        case "back": back()
        case "composer":
            if let selected {
                focus(.composer(selected))
                placeCaret(.composer(selected), at: point)
            }
        case "send": send()
        case "message":
            if let number, let c = conversation(selected),
               c.messages.contains(where: { $0.id == number && $0.meeting }) {
                blur()
                meetingOpen = true
                set(\.meeting, 1)
            } else {
                blur()
            }
        case "messages", "list", "home", "meeting":
            blur()
        case "contactClose":
            if contactOpen { toggleContact() }
        case "contactEdit":
            if let c = conversation(selected) {
                contactEditor = TextEditorState(text: c.name)
                focus(.contactName(c.id))
            }
        case "contactName":
            if let selected { placeCaret(.contactName(selected), at: point) }
        case "contactSave":
            if case .contactName(let cid) = focused, let i = index(cid) {
                let name = contactEditor.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { conversations[i].name = name }
            }
            blur()
        case "contactCancel": blur()
        case "contactToggle":
            if let number, let i = index(selected), conversations[i].settings.indices.contains(number) {
                conversations[i].settings[number].toggle()
            }
        case "call", "video", "mail":
            if let c = conversation(selected) {
                let value: String
                if kind == "call" {
                    value = "tel:" + c.phone.filter { $0.isNumber || $0 == "+" }
                } else if kind == "video" {
                    value = "facetime:" + c.email
                } else {
                    value = "mailto:" + c.email
                }
                if let url = URL(string: value) { onOpenURL?(url) }
            }
        case "showContacts":
            if let c = conversation(selected) { onCopy?(c.email) }
        case "homeAdd":
            homeItems.append((homeItems.last ?? 0) + 1)
        case "homeRow":
            if let number {
                homeDetail = number
                homeDisplayed = number
                homeSource = elementRect(id)
                set(\.homePush, 1)
            }
        case "overlayDismiss":
            overlaySidebarOpen = false
            set(\.overlaySidebar, 0)
        default: break
        }
    }

    func performPopup(_ action: String) {
        guard let p = popup else { return }
        switch (p, action) {
        case let (.message(cid, mid), "copy"):
            if let m = conversation(cid)?.messages.first(where: { $0.id == mid }) { onCopy?(m.text) }
            dismissPopup()
        case let (.message(cid, mid), "delete"):
            deleteMessage(mid, from: cid)
            dismissPopup()
        case let (.conversation(cid), "delete"):
            showPopup(.confirmDeletion([cid]), anchor: popupAnchor)
        case let (.confirmDeletion(ids), "delete"):
            deleteConversations(ids)
            dismissPopup()
        case (.editInput, "copy"):
            if let f = focused {
                let e = editor(f)
                onCopy?(e.selectedText.isEmpty ? e.text : e.selectedText)
            }
            dismissPopup()
        case (.editInput, "paste"):
            if let f = focused, let text = onPaste?() {
                edit(f) { e in
                    let value = f == .search ? text.replacingOccurrences(of: "\n", with: " ") : text
                    e.insertText(value)
                }
                textChanged()
            }
            dismissPopup()
        case (.editInput, "all"):
            if let f = focused { edit(f) { $0.perform(.selectAll) } }
            dismissPopup()
        case (_, "cancel"):
            dismissPopup()
        default: break
        }
    }

    func elementRect(_ id: String) -> CGRect {
        elements.last(where: { $0.id == id })?.rect ?? CGRect(x: viewport.width / 2, y: viewport.height / 2, width: 1, height: 1)
    }

    func fieldKey(_ f: InputField) -> String {
        switch f {
        case .search: return "search"
        case .composer: return "composer"
        case .contactName: return "contactName"
        }
    }

    func placeCaret(_ f: InputField, at point: CGPoint) {
        guard let placement = editors[fieldKey(f)], let atlas else { return }
        let local = CGPoint(x: point.x - placement.origin.x, y: point.y - placement.origin.y)
        let offset = placement.layout.utf16Offset(atLocalPoint: local, atlas: atlas)
        let move = { (e: inout TextEditorState) in
            e.unmarkText()
            let o = min(max(0, offset), e.utf16Length)
            e.setSelection(utf16Range: o..<o)
        }
        if f == .search {
            move(&search)
        } else {
            edit(f, move)
        }
    }

    public var modalMinZOrder: Int? {
        if popup != nil { return 100 }
        if overlaySidebarOpen { return 80 }
        if contactOpen && isContactSheet { return 70 }
        return nil
    }

    var isContactSheet: Bool { !isSplit && viewport.width < 600 }

    // MARK: Animation

    public func step(dt: Float, viewportPt: CGSize, now: CFTimeInterval) -> Bool {
        configure(size: viewportPt)
        animationRecorder?.beforeStep()
        let scale = animationRecorder.map { $0.animationSpeedFromHost ? 1 : $0.timeScale } ?? 1
        let d = CGFloat(max(0, min(dt, 0.1))) / CGFloat(scale)
        var active = false
        let keys: [ReferenceWritableKeyPath<ChatScene, Spring>] = [
            \.sidebar, \.overlaySidebar, \.detail, \.expansion, \.contact, \.meeting,
            \.homePush, \.selection, \.timestamps, \.rowSwipe, \.popupAnimation,
            \.searchFocus, \.keyboard, \.tabMinimize, \.dividerReturn
        ]
        for key in keys {
            if key == \.timestamps && gesture?.kind == .timestamp { continue }
            if key == \.rowSwipe && gesture?.kind == .rowSwipe { continue }
            if key == \.detail && gesture?.kind == .back { continue }
            if let driver = openingDriver, case .scrub = driver.mode,
               key == \.detail || key == \.sidebar {
                active = true
                continue
            }
            if reduceMotion && self[keyPath: key].isActive {
                self[keyPath: key].snap(self[keyPath: key].target)
                active = true
            } else {
                let pane = key == \.sidebar || key == \.detail || key == \.expansion
                // Let the list and its divider leave with the contact over a slightly longer slide.
                let response: CGFloat = key == \.contact ? 18 : (pane ? 24 : 16)
                if self[keyPath: key].step(d, response: response) {
                    active = true
                }
            }
        }
        if let driver = openingDriver, case .reverse = driver.mode, driver.resumed, !detail.isActive {
            animationRecorder?.completeDriver(self)
        }
        if bubbleResize != nil && !expansion.isActive { bubbleResize = nil }
        animationRecorder?.updateTransitions()
        if animationRecorder?.isRecording == true { active = true }

        if rowSwipe.value == 0 && rowSwipe.target == 0 && gesture?.kind != .rowSwipe { swipedRow = nil }
        if popup == nil && popupAnimation.value == 0 { displayedPopup = nil }
        if selected == nil && !selecting && detail.value == 0 { displayed = nil }
        if homeDetail == nil && homePush.value == 0 { homeDisplayed = nil }

        if listScroll.step(d, reduceMotion: reduceMotion) { active = true }
        if homeScroll.step(d, reduceMotion: reduceMotion) { active = true }
        if contactScroll.step(d, reduceMotion: reduceMotion) { active = true }
        if !isSplit {
            if listScroll.offset < -24 { compactSearchVisible = true }
            else if listScroll.offset > 12 && focused != .search && query.isEmpty { compactSearchVisible = false }
        }

        for i in conversations.indices {
            if conversations[i].scroll.step(d, reduceMotion: reduceMotion) {
                updateReadingPosition(i)
                active = true
            }
            if conversations[i].sendShift.isActive {
                conversations[i].sendShift.step(d, response: 18)
                active = true
            }
            for id in Array(conversations[i].sending.keys) {
                conversations[i].sending[id]?.step(d, response: 15, damping: 0.72)
                if conversations[i].sending[id]?.isActive == false {
                    conversations[i].sending[id] = nil
                    conversations[i].sendSources[id] = nil
                }
                active = true
            }
            for m in conversations[i].messages.indices where conversations[i].messages[m].deleted {
                conversations[i].messages[m].removal.step(d, response: 18)
                active = true
            }
            conversations[i].messages.removeAll { $0.deleted && $0.removal.value >= 1 }
        }

        if var g = gesture, g.kind == .pending {
            g.elapsed += d
            gesture = g
            if g.elapsed >= 0.45 {
                longPress()
            } else {
                active = true
            }
        }
        return active
    }

    func updateReadingPosition(_ i: Int) {
        let s = conversations[i].scroll
        if s.offset <= 0.5 {
            conversations[i].reading = .latest
        } else if s.maximum > 0 && s.offset >= s.maximum - 0.5 {
            conversations[i].reading = .oldest
        } else {
            conversations[i].reading = .history(id: -1, distanceFromBottom: s.offset)
        }
    }

    func measure(_ m: Message, paneWidth: CGFloat) -> MessagePlacement {
        let available = max(40, paneWidth - 40)
        let maxBubble = max(60, floor(min(paneWidth * 0.80, available)))
        let key = MeasureKey(id: m.id, width: Int((maxBubble * 2).rounded()), font: Int((fontScale * 100).rounded()))
        if let cached = measurements[key] { return cached }
        guard let atlas else {
            return MessagePlacement(message: m, lines: [m.text], width: min(maxBubble, 200), height: 40)
        }
        let size = 17 * fontScale
        let measuring = animationRecorder?.isRecording == true
        let measurementStart = measuring ? CACurrentMediaTime() : 0
        let lines = atlas.wrapLines(text: m.text, role: .regular, sizePt: size, maxWidthPt: max(16, maxBubble - 28)).map(\.text)
        let textWidth = lines.map { atlas.measureWidth(text: $0, role: .regular, sizePt: size) }.max() ?? 0
        let width = min(maxBubble, max(44, ceil(textWidth) + 28))
        let height = max(m.meeting ? 44 : 0, CGFloat(max(1, lines.count)) * 21 * fontScale + 18)
        let result = MessagePlacement(message: m, lines: lines, width: width, height: height)
        if measurements.count > 3000 { measurements.removeAll(keepingCapacity: true) }
        measurements[key] = result
        if measuring {
            animationRecorder?.event("message.size", "measure", [
                "message": "\(m.id)",
                "maximumBubbleWidth": "\(Double(maxBubble))",
                "fontScale": "\(Double(fontScale))",
            ], duration: CACurrentMediaTime() - measurementStart)
        }
        return result
    }
}

struct Palette {
    let light: Bool
    var background: Color { light ? rgb(0xFFFFFF) : rgb(0x000000) }
    var label: Color { light ? rgb(0x000000) : rgb(0xFFFFFF) }
    var secondary: Color { light ? rgb(0x8A8A8E) : rgb(0x98989F) }
    var separator: Color { light ? rgb(0xE5E5EA) : rgb(0x38383A) }
    var incoming: Color { light ? rgb(0xE9E9EB) : rgb(0x262628) }
    var blue: Color { light ? rgb(0x0088FF) : rgb(0x0091FF) }
    var sidebar: Color { light ? rgb(0xEDF0F2) : rgb(0x1C1C1E) }
    var grouped: Color { light ? rgb(0xF2F2F7) : rgb(0x181C1F) }
    var groupedRow: Color { light ? rgb(0xFFFFFF) : rgb(0x333940) }
    var red: Color { rgb(0xFF3B30) }
}
