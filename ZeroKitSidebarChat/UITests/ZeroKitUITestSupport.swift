import Foundation
import SnapshotTesting
import Testing
import UIKit
import XCUIAutomation

@MainActor
class ZeroKitUITestSupport {
    let app = XCUIApplication()
    let timeout: TimeInterval = 10

    init() throws {
        try #require(ZeroKitUITestDevice.ownsDevice, "Acquire the UI test device before launching the app")
        let env = ProcessInfo.processInfo.environment
        if let orientation = env["ZEROKIT_UI_ORIENTATION"] {
            XCUIDevice.shared.orientation = orientation == "landscape" ? .landscapeLeft : .portrait
        }
        app.launchArguments = [
            "-AppleLanguages", "(en-US)",
            "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL",
        ]
        app.launchEnvironment["ZEROKIT_UI_TESTING"] = "1"
        app.launch()
        if let orientation = env["ZEROKIT_UI_ORIENTATION"] {
            try wait("Rotate to \(orientation)") {
                let size = self.app.windows.firstMatch.frame.size
                return size.width > 0 && (size.width > size.height) == (orientation == "landscape")
            }
        }
        try show("homeRow:1")
    }

    func value(_ id: String) -> String {
        element(id).value as? String ?? ""
    }

    func expectValue(_ id: String, _ expected: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try wait("\(id) has value \(expected)", sourceLocation: sourceLocation) {
            self.element(id).exists && self.value(id) == expected
        }
    }

    func expectLabel(_ id: String, _ expected: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try wait("\(id) has label \(expected)", sourceLocation: sourceLocation) {
            self.element(id).exists && self.element(id).label == expected
        }
    }

    func expectSelected(_ id: String, _ selected: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try wait("\(id) selection is \(selected)", sourceLocation: sourceLocation) {
            self.element(id).exists && self.element(id).isSelected == selected
        }
    }

    func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    func drag(from start: CGPoint, to end: CGPoint) {
        point(start.x, start.y).press(
            forDuration: 0.05, thenDragTo: point(end.x, end.y),
            withVelocity: .slow, thenHoldForDuration: 0.2
        )
    }

    func longPress(_ e: XCUIElement, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try #require(e.waitForExistence(timeout: timeout), "Show \(e)", sourceLocation: sourceLocation)
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1)
    }

    func dismissMenu() throws {
        let dismiss = try show("popup.dismiss")
        let frame = dismiss.frame
        let controls = ["popup:copy", "popup:delete", "popup:cancel", "popup:paste", "popup:all"]
            .map { element($0) }
            .filter { $0.exists }
            .map { $0.frame.insetBy(dx: -8, dy: -8) }
        let candidates = [
            CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.15),
            CGPoint(x: frame.minX + frame.width * 0.95, y: frame.midY),
            CGPoint(x: frame.minX + frame.width * 0.05, y: frame.midY),
            CGPoint(x: frame.midX, y: frame.midY),
            CGPoint(x: frame.minX + frame.width * 0.95, y: frame.minY + frame.height * 0.15),
        ]
        let target = try #require(candidates.first { candidate in
            !controls.contains { $0.contains(candidate) }
        }, "Find a point outside the menu")
        point(target.x, target.y).tap()
        try gone("popup.dismiss")
    }

    func switchConversation(to index: Int) async throws {
        try await showConversationList()
        try tap("row:\(index)")
        try show("composer")
        try await settle()
    }

    var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var isSplit: Bool {
        let size = app.windows.firstMatch.frame.size
        return isPad ? size.width >= 600 : size.width >= 600 && size.width > size.height
    }

    func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func message(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'message:' AND label == %@", text)
        ).firstMatch
    }

    @discardableResult
    func show(_ id: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> XCUIElement {
        let e = element(id)
        let exists = e.waitForExistence(timeout: timeout)
        if !exists { recordFailureState() }
        try #require(exists, "Show \(id)", sourceLocation: sourceLocation)
        return e
    }

    func tap(_ id: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try show(id, sourceLocation: sourceLocation).coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
        ).tap()
    }

    func tap(_ e: XCUIElement, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let exists = e.waitForExistence(timeout: timeout)
        if !exists { recordFailureState() }
        try #require(exists, "Show \(e)", sourceLocation: sourceLocation)
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func gone(_ id: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try wait("Hide \(id)", sourceLocation: sourceLocation) { !self.element(id).exists }
    }

    func wait(
        _ description: String,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ condition: () -> Bool
    ) throws {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        let satisfied = condition()
        if !satisfied { recordFailureState() }
        try #require(satisfied, Comment(rawValue: description), sourceLocation: sourceLocation)
    }

    func recordFailureState() {
        print("UI HIERARCHY AT FAILURE\n\(app.debugDescription)")
        if let png = screenshot().pngData() {
            Attachment.record(png, named: "failure.png")
        }
    }

    func settle(_ seconds: Double = 0.8) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    func navigate(_ section: String) throws {
        let id = "nav:\(section)"
        if !element(id).exists {
            try tap("sidebar")
        }
        try tap(id)
    }

    func openConversation(_ index: Int = 0) async throws {
        try navigate("chat")
        try tap("row:\(index)")
        try show("composer")
        try await settle()
    }

    func showConversationList() async throws {
        if !isSplit {
            if element("back").exists { try tap("back") }
        } else if element("expand").exists && element("expand").label == "Show Conversations" {
            try tap("expand")
        }
        try show("list")
        try await settle()
    }

    func drag(_ e: XCUIElement, from: CGVector, to: CGVector) {
        let start = e.coordinate(withNormalizedOffset: from)
        let end = e.coordinate(withNormalizedOffset: to)
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    func type(_ text: String, into id: String) throws {
        try tap(id)
        app.typeText(text)
        try wait("Enter text into \(id)") {
            (self.element(id).value as? String) == text
        }
    }

    func openSearch() throws {
        try navigate("chat")
        if !element("search").exists {
            let list = try show("list")
            drag(list, from: CGVector(dx: 0.5, dy: 0.25), to: CGVector(dx: 0.5, dy: 0.5))
        }
        try show("search")
    }

    func openMeetingPlace() async throws {
        let meeting = message("Open Meeting Place")
        for _ in 0..<10 {
            if meeting.exists {
                let frame = meeting.frame
                let title = element("title")
                let composer = element("composer")
                if (!title.exists || frame.minY >= title.frame.maxY)
                    && (!composer.exists || frame.maxY <= composer.frame.minY)
                    && frame.height >= 40 { break }
            }
            let messages = try show("messages")
            let below = meeting.exists && element("composer").exists
                && meeting.frame.maxY > element("composer").frame.minY
            if below {
                drag(messages, from: CGVector(dx: 0.5, dy: 0.6), to: CGVector(dx: 0.5, dy: 0.45))
            } else if meeting.exists {
                drag(messages, from: CGVector(dx: 0.5, dy: 0.4), to: CGVector(dx: 0.5, dy: 0.55))
            } else {
                drag(messages, from: CGVector(dx: 0.5, dy: 0.3), to: CGVector(dx: 0.5, dy: 0.75))
            }
        }
        try tap(meeting)
        try show("meeting")
        try await settle()
    }

    func screenshot() -> UIImage {
        let image = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
        }
    }

    func assertScreen(
        _ name: String,
        fileID: StaticString = #fileID,
        file: StaticString = #filePath,
        line: UInt = #line,
        column: UInt = #column
    ) async throws {
        let sourceLocation = SourceLocation(
            fileID: String(describing: fileID),
            filePath: String(describing: file),
            line: Int(line),
            column: Int(column)
        )
        try await settle(1.5)
        let image = screenshot()
        let png = try #require(image.pngData())
        Attachment.record(png, named: "\(name).png", sourceLocation: sourceLocation)
        #if targetEnvironment(simulator)
        let env = ProcessInfo.processInfo.environment
        let window = app.windows.firstMatch.frame
        let orientation = window.width > window.height ? "landscape" : "portrait"
        let appearance = env["ZEROKIT_UI_APPEARANCE"]
            ?? (UITraitCollection.current.userInterfaceStyle == .dark ? "dark" : "light")
        let model = (env["SIMULATOR_MODEL_IDENTIFIER"] ?? "device").replacingOccurrences(of: ",", with: "-")
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("__Snapshots__")
        let referenceName = "\(name)-\(model)-\(orientation)-\(appearance)"
        let recording = env["ZEROKIT_RECORD_SNAPSHOTS"] == "1"
        let failure = verifySnapshot(
            of: image,
            as: .image(precision: 0.99, perceptualPrecision: 0.98),
            named: referenceName,
            record: recording ? .all : .never,
            snapshotDirectory: directory.path,
            fileID: fileID,
            file: file,
            testName: "screen",
            line: line,
            column: column
        )
        if recording {
            let expected = directory.appendingPathComponent("screen.\(referenceName).png")
            try #require(FileManager.default.fileExists(atPath: expected.path),
                         Comment(rawValue: failure ?? "Record \(referenceName)"),
                         sourceLocation: sourceLocation)
        } else {
            try #require(failure == nil, Comment(rawValue: failure ?? ""), sourceLocation: sourceLocation)
        }
        #endif
    }
}

enum ZeroKitUITestDevice {
    @TaskLocal static var ownsDevice = false
}

struct ZeroKitUITestDeviceTrait: TestTrait, SuiteTrait, TestScoping {
    typealias TestScopeProvider = Self
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
        testCase == nil ? nil : self
    }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        await ZeroKitUITestGate.shared.acquire()
        do {
            try Task.checkCancellation()
            try await ZeroKitUITestDevice.$ownsDevice.withValue(true) {
                try await function()
            }
        } catch {
            await ZeroKitUITestGate.shared.release()
            throw error
        }
        await ZeroKitUITestGate.shared.release()
    }
}

private actor ZeroKitUITestGate {
    static let shared = ZeroKitUITestGate()
    private var owned = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !owned {
            owned = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty {
            owned = false
        } else {
            waiting.removeFirst().resume()
        }
    }
}
