#if os(macOS)
import AppKit
import XCTest
import ZeroKitCore
import ZeroKitMac
import ZeroKitTestKit
@testable import ZeroKitChatCore

@MainActor
final class ChatSceneTests: XCTestCase {
    private var harness: ZeroKitTestHarness!
    private var scene: ChatScene!

    private func start(_ size: CGSize = CGSize(width: 951, height: 669), pad: Bool = false, light: Bool = true) throws {
        scene = ChatScene()
        scene.isPad = pad
        harness = try ZeroKitTestHarness(controller: ZeroKitMacSceneControllerAdapter(scene),
                                         viewportPt: size, scale: 2, isLightMode: light)
        try settle()
    }

    private func settle() throws {
        harness.step(frames: 120, dt: 1.0 / 60.0)
        try harness.renderFrame()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws {
        try harness.renderFrame()
        guard let e = scene.elements.last(where: { $0.id == id && $0.interactive }) else {
            XCTFail("Missing element \(id). Available: \(scene.elements.map(\.id))", file: file, line: line)
            return
        }
        let p = CGPoint(x: e.rect.midX, y: e.rect.midY)
        _ = scene.handlePointerDown(pointPt: p, clickCount: 1, modifiers: [])
        scene.handlePointerUp(pointPt: p, cancelled: false)
        if !scene.suppressHostTap { scene.perform(id, at: p) }
        try settle()
    }

    private func drag(_ from: CGPoint, _ to: CGPoint) throws {
        _ = scene.handlePointerDown(pointPt: from, clickCount: 1, modifiers: [])
        for i in 1...10 {
            let t = CGFloat(i) / 10
            scene.handlePointerDrag(pointPt: CGPoint(x: mix(from.x, to.x, t), y: mix(from.y, to.y, t)))
        }
        scene.handlePointerUp(pointPt: to, cancelled: false)
        try settle()
    }

    private func snapshot(_ name: String) throws {
        let frame = try harness.renderFrame()
        guard let dir = ProcessInfo.processInfo.environment["ZEROKIT_CHAT_SNAPSHOTS"] else { return }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let rep = NSBitmapImageRep(cgImage: frame.image)
        try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    func testHomeAndSplitNavigation() throws {
        try start()
        try snapshot("home")
        try tap("homeAdd")
        XCTAssertEqual(scene.homeItems.count, 21)
        try tap("homeRow:1")
        XCTAssertEqual(scene.homeDetail, 1)
        try tap("back")
        XCTAssertNil(scene.homeDetail)

        try tap("nav:chat")
        XCTAssertTrue(scene.sidebarOpen)
        try snapshot("sidebar")
        try tap("row:1")
        XCTAssertEqual(scene.selected, 1)
        XCTAssertFalse(scene.sidebarOpen)
        XCTAssertEqual(scene.listRect.maxX, scene.detailRect.minX, accuracy: 0.5)
        try snapshot("conversation")

        let divider = try XCTUnwrap(scene.dividerX)
        try drag(CGPoint(x: divider, y: 330), CGPoint(x: 100, y: 330))
        XCTAssertEqual(scene.listRect.width, 280, accuracy: 1)
        try drag(CGPoint(x: scene.dividerX!, y: 330), CGPoint(x: 900, y: 330))
        XCTAssertEqual(scene.listRect.width, 951 / 2, accuracy: 1)

        try tap("expand")
        XCTAssertTrue(scene.expanded)
        XCTAssertEqual(scene.detailRect.width, 951, accuracy: 1)
        try tap("title")
        XCTAssertTrue(scene.contactOpen)
        XCTAssertGreaterThanOrEqual(scene.contactRect.width, 320)
        try snapshot("contact")
        try tap("contactToggle:0")
        XCTAssertTrue(scene.conversation(1)!.settings[0])
        try tap("contactClose")
        XCTAssertTrue(scene.expanded)
        try tap("expand")
        XCTAssertFalse(scene.expanded)

        try tap("row:1")
        XCTAssertNil(scene.selected)
        XCTAssertTrue(scene.sidebarOpen)
    }

    func testMessagesDraftsAndSearch() throws {
        try start()
        try tap("nav:chat")
        try tap("row:1")
        try tap("composer")
        scene.insert("Hello\nこんにちは 👋", into: .composer(1))
        try settle()
        XCTAssertGreaterThan(scene.composerRect.height, 41)
        try tap("row:2")
        XCTAssertEqual(scene.conversation(1)?.draft.text, "Hello\nこんにちは 👋")
        try tap("row:1")
        try tap("send")
        XCTAssertEqual(scene.conversation(1)?.latest, "Hello\nこんにちは 👋")
        XCTAssertEqual(scene.conversation(1)?.draft.text, "")

        let sent = try XCTUnwrap(scene.conversation(1)?.visibleMessages.last)
        let r = try XCTUnwrap(scene.messageRects[sent.id])
        XCTAssertLessThanOrEqual(r.maxY, scene.composerRect.minY)
        _ = scene.handlePointerDown(pointPt: CGPoint(x: r.midX, y: r.midY), clickCount: 1, modifiers: [])
        harness.step(frames: 40, dt: 1.0 / 60.0)
        XCTAssertEqual(scene.popup, .message(conversation: 1, message: sent.id))
        scene.handlePointerUp(pointPt: CGPoint(x: r.midX, y: r.midY), cancelled: false)
        try settle()
        try snapshot("message-menu")
        var copied: String?
        scene.onCopy = { copied = $0 }
        try tap("popup:copy")
        XCTAssertEqual(copied, sent.text)

        scene.showPopup(.message(conversation: 1, message: sent.id), anchor: r)
        try tap("popup:delete")
        XCTAssertEqual(scene.conversation(1)?.latest, "See you at two!")

        try tap("search")
        scene.insert("lemon", into: .search)
        try settle()
        XCTAssertTrue(scene.searchResults().isEmpty)
        try tap("scope:messages")
        XCTAssertEqual(scene.searchResults().count, 40)
        XCTAssertEqual(scene.searchResults().first?.preview, "I had the lemon cake last week.")
        try snapshot("search")
        scene.edit(.search) { $0.setText("no matching message") }
        try settle()
        XCTAssertTrue(scene.searchResults().isEmpty)
        try tap("searchClear")
        XCTAssertEqual(scene.searchResults().count, 40)
    }

    func testConversationDeletionAndScrolling() throws {
        try start()
        try tap("nav:chat")
        try tap("row:1")
        let p = CGPoint(x: scene.detailRect.midX, y: 220)
        try drag(p, CGPoint(x: p.x, y: 520))
        let i = try XCTUnwrap(scene.index(1))
        XCTAssertGreaterThan(scene.conversations[i].scroll.offset, 0)
        try tap("expand")
        XCTAssertGreaterThan(scene.conversations[i].scroll.offset, 0)
        try tap("expand")

        try tap("select")
        try tap("row:0")
        try tap("row:1")
        XCTAssertEqual(scene.checked, [0, 1])
        try snapshot("selection")
        try tap("trash")
        try tap("popup:cancel")
        XCTAssertEqual(scene.conversations.count, 40)
        try tap("trash")
        try tap("popup:delete")
        XCTAssertEqual(scene.conversations.count, 38)
        XCTAssertNil(scene.selected)
        try tap("done")
        XCTAssertFalse(scene.selecting)

        let row = try XCTUnwrap(scene.elements.first(where: { $0.id == "row:2" })).rect
        try drag(CGPoint(x: row.maxX - 30, y: row.midY), CGPoint(x: row.maxX - 130, y: row.midY))
        XCTAssertEqual(scene.swipedRow, 2)
        try tap("swipeDelete:2")
        try tap("popup:delete")
        XCTAssertNil(scene.conversation(2))
    }

    func testCompactAndPadLayouts() throws {
        try start(CGSize(width: 402, height: 874), light: false)
        try tap("nav:chat")
        try snapshot("phone-list")
        try tap("row:0")
        XCTAssertEqual(scene.detailRect.width, 402, accuracy: 1)
        try snapshot("phone-conversation")
        try tap("title")
        XCTAssertTrue(scene.isContactSheet)
        try snapshot("phone-contact")
        try tap("contactClose")
        try tap("back")
        XCTAssertNil(scene.selected)

        try start(CGSize(width: 1194, height: 834), pad: true)
        try tap("nav:chat")
        try tap("row:1")
        XCTAssertTrue(scene.sidebarOpen)
        XCTAssertEqual(scene.listRect.minX, scene.sidebarWidth, accuracy: 1)
        try tap("title")
        try snapshot("pad-contact")
        XCTAssertEqual(scene.detailRect.maxX, scene.contactRect.minX, accuracy: 1)
        try tap("contactClose")
        XCTAssertTrue(scene.sidebarOpen)

        _ = try harness.resize(to: CGSize(width: 834, height: 1194))
        try settle()
        XCTAssertEqual(scene.selected, 1)
        if !scene.sidebarOpen { try tap("sidebar") }
        XCTAssertNil(scene.selected)
        try tap("row:3")
        XCTAssertEqual(scene.selected, 3)
        XCTAssertFalse(scene.sidebarOpen)
    }

    func testCompactSearchAppearsBelowTitleClearOfTabs() throws {
        try start(CGSize(width: 402, height: 874))
        try tap("nav:chat")
        XCTAssertFalse(scene.elements.contains { $0.id == "search" })
        try drag(CGPoint(x: 200, y: 200), CGPoint(x: 200, y: 400))
        XCTAssertTrue(scene.compactSearchVisible)

        let search = try XCTUnwrap(scene.elements.last { $0.id == "search" }).rect
        let title = try XCTUnwrap(scene.elements.last { $0.id == "listTitle" }).rect
        let scope = try XCTUnwrap(scene.elements.last { $0.id == "scope:messages" }).rect
        let row = try XCTUnwrap(scene.elements.last { $0.id == "row:0" }).rect
        let tab = try XCTUnwrap(scene.elements.last { $0.id == "nav:chat" }).rect
        XCTAssertGreaterThanOrEqual(search.minY, title.maxY)
        XCTAssertLessThanOrEqual(search.maxY, scope.minY)
        XCTAssertLessThanOrEqual(scope.maxY, row.minY)
        XCTAssertFalse(search.intersects(tab))
        try snapshot("phone-search")

        try tap("search")
        scene.insert("Jamie", into: .search)
        try settle()
        XCTAssertEqual(scene.searchResults().map { $0.conversation.name }, ["Jamie Chen"])
        try tap("searchClose")
        let closed = try XCTUnwrap(scene.elements.last { $0.id == "search" }).rect
        XCTAssertEqual(closed.minY, search.minY, accuracy: 1)
        XCTAssertEqual(scene.searchResults().count, 1)
    }

    func testListContentSlidesWithListDuringExpansionAndContact() throws {
        try start()
        try tap("nav:chat")
        try tap("row:1")
        let initial = try XCTUnwrap(scene.elements.last { $0.id == "search" }).rect
        let initialList = scene.listRect

        for action in ["expand", "title"] {
            scene.perform(action, at: .zero)
            for phase in 0..<2 {
                for _ in 0..<4 {
                    harness.step(frames: 1, dt: 1.0 / 60.0)
                    try harness.renderFrame()
                    let offset = scene.listRect.minX - initialList.minX
                    let search = try XCTUnwrap(scene.elements.last { $0.id == "search" }).rect
                    let expected = initial.offsetBy(dx: offset, dy: 0)
                    XCTAssertEqual(search.minX, max(0, expected.minX), accuracy: 1, "\(action) phase \(phase)")
                    XCTAssertEqual(search.maxX, expected.maxX, accuracy: 1, "\(action) phase \(phase)")
                    let title = try XCTUnwrap(scene.elements.last { $0.id == "listTitle" }).rect
                    XCTAssertEqual(title.minX, max(0, 80 + offset), accuracy: 1, "\(action) phase \(phase)")
                }
                if phase == 0 { scene.perform(action, at: .zero) }
            }
            try settle()
        }
    }

    func testSidebarTransitionShowsOneButtonClearOfListTitle() throws {
        try start()
        try tap("nav:chat")
        try tap("row:1")
        scene.closeConversation(showSidebar: true)
        for phase in 0..<2 {
            for _ in 0..<5 {
                harness.step(frames: 1, dt: 1.0 / 60.0)
                try harness.renderFrame()
                let buttons = scene.elements.filter { $0.id == "sidebar" && $0.interactive }
                XCTAssertEqual(buttons.count, 1, "phase \(phase)")
                let button = try XCTUnwrap(buttons.first).rect
                let title = try XCTUnwrap(scene.elements.last { $0.id == "listTitle" }).rect
                XCTAssertLessThanOrEqual(button.maxX, title.minX, "phase \(phase)")
            }
            if phase == 0 { scene.openConversation(2) }
        }
        try settle()
    }

    func testDismissedMenuImmediatelyReleasesUnderlyingControls() throws {
        try start(CGSize(width: 402, height: 874))
        try tap("nav:chat")
        try tap("row:0")
        let message = try XCTUnwrap(scene.messageRects[27])
        let p = CGPoint(x: message.midX, y: message.midY)
        for _ in 0..<2 {
            _ = scene.handlePointerDown(pointPt: p, clickCount: 1, modifiers: [])
            harness.step(frames: 40, dt: 1.0 / 60.0)
            scene.handlePointerUp(pointPt: p, cancelled: false)
            XCTAssertEqual(scene.popup, .message(conversation: 0, message: 27))
            try settle()
            scene.dismissPopup()
            _ = scene.step(dt: 1.0 / 60.0, viewportPt: scene.viewport, now: 0)
            try harness.renderFrame()
            XCTAssertNotNil(scene.displayedPopup)
            XCTAssertEqual(scene.element(at: p)?.id, "message:27")
            XCTAssertFalse(scene.elements.contains { $0.id == "popup.dismiss" || $0.id.hasPrefix("popup:") })
        }
    }

    func testComposerMenuStaysAboveKeyboard() throws {
        try start(CGSize(width: 1366, height: 1024), pad: true)
        try tap("nav:chat")
        try tap("row:0")
        let composer = try XCTUnwrap(scene.elements.last { $0.id == "composer" }).rect
        scene.focus(.composer(0))
        scene.showPopup(.editInput, anchor: composer)
        scene.keyboardHeight = 498
        scene.keyboard.snap(498)
        try settle()

        for id in ["popup:copy", "popup:paste", "popup:all"] {
            let item = try XCTUnwrap(scene.elements.last { $0.id == id })
            XCTAssertLessThanOrEqual(item.rect.maxY, 1024 - 498)
            XCTAssertGreaterThanOrEqual(item.rect.minY, scene.safe.top)
        }
        let paste = try XCTUnwrap(scene.elements.last { $0.id == "popup:paste" }).rect
        XCTAssertLessThanOrEqual(paste.maxY, scene.composerRect.minY)
        scene.onPaste = { "Copied message" }
        try tap("popup:paste")
        XCTAssertEqual(scene.conversation(0)?.draft.text, "Copied message")

        let messages = try XCTUnwrap(scene.conversation(0)?.visibleMessages)
        let latest = try XCTUnwrap(messages.last)
        let bubble = try XCTUnwrap(scene.messageRects[latest.id])
        scene.showPopup(.message(conversation: 0, message: latest.id), anchor: bubble)
        try settle()
        let delete = try XCTUnwrap(scene.elements.last { $0.id == "popup:delete" }).rect
        XCTAssertLessThanOrEqual(delete.maxY, 1024 - 498)
        try tap("popup:delete")
        XCTAssertEqual(scene.conversation(0)?.visibleMessages.map(\.id), messages.dropLast().map(\.id))
    }

    func testInterruptedTransitionSettlesAndStopsRendering() throws {
        try start()
        try tap("nav:chat")
        scene.openConversation(1)
        harness.step(frames: 8, dt: 1.0 / 60.0)
        let progress = scene.detail.value
        XCTAssertGreaterThan(progress, 0)
        XCTAssertLessThan(progress, 1)
        scene.closeConversation(showSidebar: true)
        XCTAssertEqual(scene.detail.value, progress, accuracy: 0.0001)
        scene.openConversation(2)
        try settle()
        XCTAssertEqual(scene.selected, 2)
        XCTAssertEqual(scene.detail.value, 1, accuracy: 0.001)
        XCTAssertFalse(scene.step(dt: 1.0 / 60.0, viewportPt: scene.viewport, now: 0))
    }
}
#endif
