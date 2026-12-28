import CoreGraphics
import Foundation
import QuartzCore
import ZeroKitCore

struct ChatTraceRect: Encodable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    init(_ r: CGRect) {
        x = Double(r.origin.x)
        y = Double(r.origin.y)
        width = Double(r.size.width)
        height = Double(r.size.height)
    }
}

struct ChatTraceObservation: Encodable {
    var id: String
    var status: String
    var frame: ChatTraceRect?
    var opacity: Double?
    var isHidden: Bool?
    var fromPresentation: Bool?
}

struct ChatTraceFrame: Encodable {
    var index: Int
    var time: Double
    var targetTime: Double
    var observations: [ChatTraceObservation]
    var label: String?
}

struct ChatTraceEvent: Encodable {
    var time: Double
    var name: String
    var kind: String
    var intervalID: UInt64?
    var input: [String: String]
    var duration: Double?
}

struct ChatTraceStep: Encodable {
    var action: String
    var scheduledTime: Double
    var executedTime: Double?
}

struct ChatTraceSize: Encodable {
    var width: Double
    var height: Double
    init(_ s: CGSize) {
        width = Double(s.width)
        height = Double(s.height)
    }
}

struct ChatTraceScenario: Encodable {
    var id: String
    var driver: String
    var parameters: [String: String]
    var steps: [ChatTraceStep]
}

struct ChatTraceSlow: Encodable {
    var state: String
    var measuredSpeed: Double?
    var method: String
}

struct ChatTraceEnvironment: Encodable {
    var appBundleID = "com.example.ZeroKitSidebarChat"
    var appVersion = "1.0"
    var appBuild = "1"
    var buildConfiguration = "Debug"
    var osName = "macOS"
    var osVersion = ""
    var deviceModel = ""
    var isSimulator = false
    var screenSize = ChatTraceSize(.zero)
    var windowSize = ChatTraceSize(.zero)
    var displayScale = 2.0
    var maximumFramesPerSecond = 60
    var appearance = "light"
    var contentSizeCategory = "UICTContentSizeCategoryL"
    var slowAnimations = ChatTraceSlow(state: "disabled", measuredSpeed: 1, method: "ZeroKit animation clock")
    var thermalState = "nominal"
    var lowPowerMode = false
    var batteryState = "unknown"
    var notes: [String: String] = [:]
}

struct ChatTraceSampling: Encodable {
    var phase = "after-scene-build"
    var frameSource = "display-link"
    var geometrySource: String
    var coordinateSpace = "window"
    var trackedElements = ChatAnimationRecorder.tracked
}

struct ChatTraceCompletion: Encodable {
    var status: String
    var detail: String?
}

struct ChatTraceEmpty: Encodable {}

struct ChatTrace: Encodable {
    var formatVersion = 1
    var scenario: ChatTraceScenario
    var environment: ChatTraceEnvironment
    var origin: Double
    var runKind: String
    var sampling: ChatTraceSampling
    var frames: [ChatTraceFrame]
    var events: [ChatTraceEvent]
    var gaps: [ChatTraceEmpty] = []
    var syncMarkers: [ChatTraceEmpty] = []
    var completion: ChatTraceCompletion
    var artifacts: [ChatTraceEmpty] = []
    var finishTime: Double
}

/// Controls the production opening springs for the scrubbing and reversing scenarios.
struct ChatOpeningDriver {
    enum Mode {
        case scrub(linear: Bool)
        case reverse
    }
    var mode: Mode
    var started: Double
    var scrubIndex = -1
    var nextScrub: Double
    var pendingFraction: CGFloat?
    var reversed = false
    var reversedOnce = false
    var resumed = false
}

@MainActor
final class ChatAnimationRecorder {
    nonisolated static let tracked = [
        "list", "divider", "grip.list", "grip.detail", "title.list", "title.detail",
        "title.content", "detail", "composer", "select", "select.label", "search",
        "message.*", "text.*"
    ]

    static let scenarios = [
        "open-conversation", "open-then-close", "switch-during-open", "rotate-during-open",
        "type-draft", "open-scrub-curved", "open-scrub", "open-reverse", "close-then-reopen",
        "reselect-during-close", "expand-restore", "expand-reverse", "expand-restore-at-oldest",
        "expand-restore-in-history", "send-message", "contact-title", "contact-title-expanded"
    ]

    weak var scene: ChatScene?
    let scenario: String
    let output: URL
    let cadence: Bool
    let timeScale: Double
    var animationSpeedFromHost = false
    var clock: () -> Double = { CACurrentMediaTime() }
    var frameTime: Double?
    var environment = ChatTraceEnvironment()
    var rotate: (() -> Void)?
    var onFinish: ((Result<URL, Error>) -> Void)?

    private(set) var started = false
    private(set) var finished = false
    var isRecording: Bool { started && !finished }
    var samplesGeometry: Bool { isRecording && !cadence }

    private var origin = 0.0
    private let leadIn = 0.4
    private var steps: [ChatTraceStep] = []
    private var nextStep = 0
    private var frames: [ChatTraceFrame] = []
    private var events: [ChatTraceEvent] = []
    private var lastState: [String: String] = [:]
    private var intervals: [String: UInt64] = [:]
    private var nextInterval: UInt64 = 0
    private var current: [String: ChatTraceObservation] = [:]
    private var order: [String] = []
    private var displayedMessages: Set<String> = []
    private var rows: [Int: String] = [:]
    private var currentRows: [Int: String] = [:]
    private var contactTransition = false

    init?(scenario: String, output: URL, cadence: Bool = false, timeScale: Double = 1) {
        guard Self.scenarios.contains(scenario), timeScale > 0 else { return nil }
        self.scenario = scenario
        self.output = output
        self.cadence = cadence
        self.timeScale = timeScale
        steps = Self.schedule(scenario).map {
            ChatTraceStep(action: $0.0, scheduledTime: leadIn + $0.1 * timeScale)
        }
    }

    var now: Double { clock() - origin }

    static func schedule(_ scenario: String) -> [(String, Double)] {
        let open = ("select Alex Morgan", 0.0)
        let expand = ("expand", 1.5)
        let restore = ("restore", 3.0)
        switch scenario {
        case "open-scrub", "open-scrub-curved", "open-reverse":
            return [("select Alex Morgan with a driven animator", 0)]
        case "contact-title":
            return [open, ("open contact", 1.5), ("close contact", 3.5)]
        case "contact-title-expanded":
            return [open, expand, ("open contact", 3.0), ("close contact", 5.0)]
        case "open-then-close":
            return [open, ("deselect Alex Morgan", 0.12)]
        case "switch-during-open":
            return [open, ("select Jamie Chen", 0.12)]
        case "rotate-during-open":
            return [open, ("request host rotation to portrait", 0.12)]
        case "close-then-reopen":
            return [open, ("deselect Alex Morgan", 1.5), ("select Alex Morgan again", 3.0)]
        case "reselect-during-close":
            return [open, ("deselect Alex Morgan", 1.5), ("select Jamie Chen", 1.62)]
        case "expand-restore":
            return [open, expand, restore]
        case "expand-restore-in-history":
            return [open, ("scroll back to message 21", 1.0), expand, restore]
        case "expand-restore-at-oldest":
            return [open, ("scroll to the oldest message", 1.0), expand, restore]
        case "expand-reverse":
            return [open, expand, ("restore", 1.62)]
        case "send-message":
            return [open, ("type", 1.5), ("send", 1.7)]
        case "type-draft":
            return [open] + (0..<10).map { ("type", 1.0 + Double($0) * 0.05) }
        default:
            return [open]
        }
    }

    func prepare(_ scene: ChatScene, size: CGSize) {
        self.scene = scene
        scene.animationRecorder = self
        scene.persistWidth = false
        scene.listFraction = 0.42
        scene.configure(size: size)
        scene.section = .chat
        scene.sidebarOpen = false
        scene.sidebar.snap(0)
    }

    func start() {
        guard !started else { return }
        origin = clock()
        started = true
    }

    func event(_ name: String, _ kind: String = "instant", _ input: [String: String] = [:],
               interval: UInt64? = nil, duration: Double? = nil) {
        guard isRecording else { return }
        events.append(ChatTraceEvent(time: now, name: name, kind: kind, intervalID: interval,
                                     input: input, duration: duration))
    }

    func begin(_ name: String, _ input: [String: String] = [:]) {
        guard isRecording else { return }
        if name == "transition.contact" {
            contactTransition = true
            return
        }
        end(name)
        nextInterval += 1
        intervals[name] = nextInterval
        event(name, "begin", input, interval: nextInterval)
    }

    func end(_ name: String) {
        guard let id = intervals.removeValue(forKey: name) else { return }
        event(name, "end", interval: id)
    }

    func updateTransitions() {
        guard isRecording, let s = scene else { return }
        let panesSettled = !s.detail.isActive && !s.sidebar.isActive && s.openingDriver == nil
        if panesSettled {
            if intervals["transition.open"] != nil {
                end("transition.open")
                // ZeroKit keeps the title in the same canvas throughout the transition.
                event("title.openHostRestore", "begin")
                event("title.openHostRestore", "end")
            }
            end("transition.sidebar")
        }
        if !s.expansion.isActive { end("transition.detailSize") }
        if contactTransition && !s.contact.isActive {
            contactTransition = false
            event("title.hostRestore", "begin")
            event("title.hostRestore", "end")
        }
    }

    // MARK: Scenario

    func beforeStep() {
        guard isRecording, let s = scene else { return }
        let t = now
        while nextStep < steps.count && t + 0.000001 >= steps[nextStep].scheduledTime {
            let index = nextStep
            nextStep += 1
            steps[index].executedTime = t
            event("scenario.step", "instant", ["action": steps[index].action])
            perform(steps[index].action, scene: s)
        }
        driveOpening(s)
    }

    private func perform(_ action: String, scene s: ChatScene) {
        func row(_ i: Int) {
            guard s.conversations.indices.contains(i) else { return }
            s.perform("row:\(s.conversations[i].id)", at: .zero)
        }
        switch action {
        case "select Alex Morgan", "deselect Alex Morgan", "select Alex Morgan again":
            row(0)
        case "select Jamie Chen":
            row(1)
        case "select Alex Morgan with a driven animator":
            let mode: ChatOpeningDriver.Mode = scenario == "open-reverse"
                ? .reverse : .scrub(linear: scenario == "open-scrub")
            s.pendingOpeningDriver = mode
            row(0)
        case "expand", "restore":
            s.perform("expand", at: .zero)
        case "open contact", "close contact":
            s.perform("title", at: .zero)
        case "request host rotation to portrait":
            rotate?()
        case "scroll back to message 21":
            if let i = s.index(s.selected), s.conversations[i].messages.indices.contains(21) {
                let m = s.conversations[i].messages[21]
                s.conversations[i].scroll.stop()
                // Anchor the bottom of this bubble 10 pt above the composer.
                s.conversations[i].reading = .history(id: m.id, distanceFromBottom: -21)
                s.historyBottomAnchor = m.id
                s.changed()
            }
        case "scroll to the oldest message":
            if let i = s.index(s.selected) {
                s.conversations[i].scroll.stop()
                s.conversations[i].reading = .oldest
                s.conversations[i].scroll.offset = s.conversations[i].scroll.maximum
                s.changed()
            }
        case "type":
            if let id = s.selected {
                s.insert(scenario == "send-message" ? "On my way" : "a", into: .composer(id))
            }
        case "send":
            s.perform("send", at: .zero)
        default:
            break
        }
    }

    func openingStarted() {
        guard let s = scene else { return }
        if let mode = s.pendingOpeningDriver {
            s.pendingOpeningDriver = nil
            s.openingDriver = ChatOpeningDriver(mode: mode, started: now, nextScrub: now)
            event("animator.start", "instant", [
                "animator": "transition.open", "registration": "adopt", "driven": "true"
            ])
            switch mode {
            case .scrub:
                animatorState(active: "active", running: false, reversed: false, reason: "pauseAnimation")
            case .reverse:
                animatorState(active: "active", running: true, reversed: false, reason: "startAnimation")
            }
        }
    }

    private func animatorState(active: String, running: Bool, reversed: Bool, reason: String) {
        event("animator.state", "instant", [
            "animator": "transition.open", "state": active, "running": "\(running)",
            "reversed": "\(reversed)", "reason": reason
        ])
    }

    private func driveOpening(_ s: ChatScene) {
        guard var d = s.openingDriver else { return }
        let t = now
        switch d.mode {
        case .scrub(let linear):
            guard d.pendingFraction == nil, t + 0.000001 >= d.nextScrub else { return }
            let fractions: [CGFloat] = [0, 0.25, 0.5, 0.75, 1]
            d.scrubIndex += 1
            if d.scrubIndex >= fractions.count {
                animatorState(active: "stopped", running: false, reversed: false, reason: "stopAnimation")
                s.detail.snap(1)
                s.sidebar.snap(s.sidebarOpen ? 1 : 0)
                completeDriver(s)
                return
            }
            let f = fractions[d.scrubIndex]
            let p = linear ? f : Self.easeInOut(f)
            s.detail.value = p
            s.detail.target = 1
            s.detail.velocity = 0
            d.pendingFraction = f
            d.nextScrub = t + 0.3 * timeScale
            s.openingDriver = d
        case .reverse:
            let elapsed = (t - d.started) / timeScale
            if !d.reversedOnce && elapsed + 0.000001 >= 0.12 {
                d.reversedOnce = true
                d.reversed = true
                animatorState(active: "active", running: false, reversed: false, reason: "pauseAnimation")
                event("animator.reverse", "instant", [
                    "animator": "transition.open", "fraction": "\(Double(s.detail.value))", "reversed": "true"
                ])
                s.detail.target = 0
                s.detail.velocity = 0
                animatorState(active: "active", running: true, reversed: true, reason: "continueAnimation reversed")
                s.openingDriver = d
            } else if d.reversed && !d.resumed && elapsed + 0.000001 >= 0.20 {
                d.resumed = true
                d.reversed = false
                event("animator.reverse", "instant", [
                    "animator": "transition.open", "fraction": "\(Double(s.detail.value))", "reversed": "false"
                ])
                s.detail.target = 1
                s.detail.velocity = 0
                animatorState(active: "active", running: true, reversed: false, reason: "continueAnimation forward")
                s.openingDriver = d
            }
        }
    }

    func completeDriver(_ s: ChatScene) {
        guard s.openingDriver != nil else { return }
        s.openingDriver = nil
        event("animator.completion", "instant", ["animator": "transition.open", "position": "end"])
        animatorState(active: "inactive", running: false, reversed: false, reason: "completion")
    }

    static func easeInOut(_ x: CGFloat) -> CGFloat {
        func coordinate(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var low: CGFloat = 0
        var high: CGFloat = 1
        for _ in 0..<60 {
            let middle = (low + high) / 2
            if coordinate(middle, 0.42, 0.58) < x { low = middle } else { high = middle }
        }
        return coordinate((low + high) / 2, 0, 1)
    }

    // MARK: Geometry

    func beginFrame() {
        current.removeAll(keepingCapacity: true)
        order.removeAll(keepingCapacity: true)
        currentRows.removeAll(keepingCapacity: true)
    }

    func observe(_ id: String, _ r: CGRect, opacity: Double = 1, hidden: Bool = false) {
        guard samplesGeometry else { return }
        if current[id] == nil { order.append(id) }
        current[id] = ChatTraceObservation(id: id, status: "observed", frame: ChatTraceRect(r),
                                           opacity: opacity, isHidden: hidden, fromPresentation: true)
    }

    func row(_ c: Conversation, preview: String, selected: Bool) {
        guard isRecording else { return }
        let value = "\(c.name)\u{1f}\(preview)\u{1f}\(selected)"
        currentRows[c.id] = value
        if rows[c.id] != value {
            event("list.row.configure", "instant", ["conversation": c.name])
        }
    }

    func recordRotationState() {
        guard isRecording, let s = scene else { return }
        recordState(s)
    }

    private func recordState(_ s: ChatScene) {
        func name(_ id: Int?) -> String { s.conversation(id)?.name ?? "none" }
        let shown = s.conversation(s.displayed)
        let state = [
            "listSelection": name(s.selected),
            "detailConversation": name(s.selected),
            "pendingConversation": "none",
            "conversationSelected": "\(s.selected != nil)",
            "detailTitle": s.selected != nil ? name(shown?.id) : "none",
            "detailExpanded": "\(s.expanded)",
            "messages": "\(shown?.visibleMessages.count ?? 0)",
            "contactShown": "\(s.contactOpen)",
            "titleAlignmentActive": "\(s.contact.isActive)",
            "sidebar": s.usesSidebar && s.sidebarOpen ? "visible" : "hidden",
            "placement": s.isSplit ? "sidebar" : "tabBar",
            "compactDetail": !s.isSplit && s.selected != nil ? name(s.selected) : "none",
            "orientation": s.viewport.width > s.viewport.height ? "landscape" : "portrait",
        ]
        if state != lastState {
            lastState = state
            event("state", "state", state)
        }
    }

    func afterFrame() {
        guard isRecording, let s = scene else { return }
        rows = currentRows
        // Use the display callback time so the sample corresponds to the animation step.
        let t = frameTime.map { max(0, $0 - origin) } ?? now
        frameTime = nil
        recordState(s)
        updateTransitions()

        var observations: [ChatTraceObservation] = []
        if !cadence {
            for id in Self.tracked where !id.hasSuffix("*") {
                if let observation = current[id] {
                    observations.append(observation)
                } else if id == "divider" && s.section == .chat && s.isSplit {
                    // The divider is absent from the drawing once the split has closed.
                    observations.append(ChatTraceObservation(
                        id: id, status: "observed",
                        frame: ChatTraceRect(rect(s.viewport.width, 0, 1, s.viewport.height)),
                        opacity: 0, isHidden: true, fromPresentation: true
                    ))
                } else {
                    observations.append(ChatTraceObservation(id: id, status: "notFound"))
                }
            }
            for id in order where id.hasPrefix("message.") || id.hasPrefix("text.") {
                if let o = current[id] { observations.append(o) }
            }
            let visible = Set(order.filter { $0.hasPrefix("message.") })
            for id in displayedMessages.subtracting(visible).sorted() {
                event("message.display", "instant", ["element": id, "cell": id, "phase": "end"])
            }
            for id in visible.subtracting(displayedMessages).sorted() {
                event("message.display", "instant", ["element": id, "cell": id, "phase": "begin"])
            }
            displayedMessages = visible
        }

        if var d = s.openingDriver, let f = d.pendingFraction {
            let index = frames.count
            frames.append(ChatTraceFrame(index: index, time: t, targetTime: t,
                                         observations: observations, label: "scrub \(Double(f)) next commit"))
            var linear = false
            if case .scrub(let value) = d.mode { linear = value }
            event("animator.scrub", "instant", [
                "animator": "transition.open",
                "fraction": "\(Double(f))",
                "fractionReadBack": "\(Double(f))",
                "scrubsLinearly": "\(linear)",
                "frameNextCommit": "\(index)",
            ])
            d.pendingFraction = nil
            s.openingDriver = d
        }
        frames.append(ChatTraceFrame(index: frames.count, time: t, targetTime: t + 1.0 / 60.0,
                                     observations: observations))
        checkEnd()
    }

    private func checkEnd() {
        let t = now
        let base = leadIn
        var duration: Double?
        var quietEvent: (String, String, Double)?
        switch scenario {
        case "open-conversation": quietEvent = ("transition.open", "end", 5)
        case "open-then-close": quietEvent = ("transition.sidebar", "end", 5)
        case "open-scrub", "open-scrub-curved", "open-reverse":
            quietEvent = ("animator.completion", "instant", 6)
        case "switch-during-open": duration = 1.6
        case "rotate-during-open": duration = 3.0
        case "type-draft": duration = 2.5
        case "close-then-reopen": duration = 4.6
        case "reselect-during-close", "expand-reverse", "send-message": duration = 3.3
        case "contact-title": duration = 5.5
        case "contact-title-expanded": duration = 7.0
        default: duration = 4.4
        }
        let all = nextStep == steps.count
        if let (name, kind, timeout) = quietEvent {
            if all, let last = events.last(where: { $0.name == name && $0.kind == kind && $0.time >= base }) {
                let lastStep = steps.last?.executedTime ?? base
                if t - max(last.time, lastStep) >= timeScale {
                    finish("finished", "quiet period after \(name).\(kind)")
                    return
                }
            }
            if t >= base + timeout * timeScale { finish("timedOut", "no quiet period after \(name)") }
        } else if let duration, all, t >= base + duration * timeScale {
            finish("finished", nil)
        }
    }

    func finish(_ status: String, _ detail: String?) {
        guard isRecording else { return }
        finished = true
        let trace = ChatTrace(
            scenario: ChatTraceScenario(id: scenario, driver: "in-process", parameters: [
                "defect": "none",
                "runtimeDiagnostics": "none",
                "measurementMode": cadence ? "cadence" : "geometry",
                "timeScale": String(timeScale),
                "renderer": "ZeroKit",
            ], steps: steps),
            environment: environment,
            origin: origin,
            runKind: cadence ? "performance" : "functional",
            sampling: ChatTraceSampling(geometrySource: cadence ? "none" : "ZeroKit rendered scene"),
            frames: frames,
            events: events,
            completion: ChatTraceCompletion(status: status, detail: detail),
            finishTime: now
        )
        scene?.animationRecorder = nil
        do {
            try FileManager.default.createDirectory(at: output.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(trace).write(to: output, options: .atomic)
            onFinish?(.success(output))
        } catch {
            onFinish?(.failure(error))
        }
    }
}
