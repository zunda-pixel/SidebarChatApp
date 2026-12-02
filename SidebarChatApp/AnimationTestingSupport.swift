import AnimationTesting
import UIKit

enum AppInstrumentation {
    @MainActor static let shared = AnimationInstrumentation(subsystem: "com.example.SidebarChatApp", category: "AnimationTesting")
    @MainActor static let animators = PropertyAnimatorHub(instrumentation: shared)
}

/// Runs an Animation Testing scenario when the app is launched with
/// `ANIMATION_TESTING_SCENARIO`. The trace and its check suite are written to
/// `tmp/AnimationTesting/` in the app container. Without the variable, this does nothing.
@MainActor
enum AnimationTestingSupport {
    private static var runner: ScenarioRunner?

    static func startIfRequested(in window: UIWindow) {
        let environment = ProcessInfo.processInfo.environment
        guard let id = environment["ANIMATION_TESTING_SCENARIO"], let scenario = AnimationScenario(rawValue: id) else { return }
        let performance = environment["ANIMATION_TESTING_RUN"] == "performance"
        let folder = FileManager.default.temporaryDirectory.appending(path: "AnimationTesting")
        try? FileManager.default.removeItem(at: folder)
        guard let tabs = window.rootViewController as? UITabBarController else { return }
        tabs.selectedTab = tabs.tabs.first { $0.identifier == "chat" }
        // Let the launch and tab change settle before the scenario starts.
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard let chatTab = tabs.selectedViewController as? ChatTabViewController else { return }
            run(scenario, chatTab: chatTab, window: window, folder: folder, performance: performance)
        }
    }

    private static func run(_ scenario: AnimationScenario, chatTab: ChatTabViewController, window: UIWindow, folder: URL, performance: Bool) {
        var parameters = ["defect": "none"]
        var configuration = "Release"
        #if DEBUG
        configuration = "Debug"
        #endif
        #if ANIMATION_TESTING_DEFECTS
        configuration += "+experimental-defects"
        parameters["defect"] = ExperimentalDefects.active ?? "none"
        #endif
        let probe = AnimationProbe(
            scenario: ScenarioRecord(id: scenario.rawValue, driver: "in-process", parameters: parameters),
            configuration: .init(samplesGeometry: !performance, buildConfiguration: configuration)
        )
        let chat = chatTab.splitChat
        chat.installAnimationTestingProbes(probe)
        probe.trackState {
            var state = chat.animationTestingState
            let compact = chatTab.compactState
            state["placement"] = compact.usesCompactStack ? "tabBar" : "sidebar"
            state["compactDetail"] = compact.title ?? "none"
            state["orientation"] = window.bounds.width > window.bounds.height ? "landscape" : "portrait"
            return state
        }
        let runner = ScenarioRunner(
            probe: probe, instrumentation: AppInstrumentation.shared,
            steps: scenario.steps(chat: chat, window: window, probe: probe, folder: folder), end: scenario.end,
            output: folder.appending(path: "\(scenario.rawValue).json")
        )
        self.runner = runner
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let suite = performance ? scenario.performanceSuite : scenario.suite
            try encoder.encode(suite).write(to: folder.appending(path: "\(scenario.rawValue).suite.json"))
        } catch {
            print("ANIMATION_TESTING_ERROR \(error)")
        }
        runner.run(in: window) { result in
            switch result {
            case let .success(url): print("ANIMATION_TESTING_TRACE \(url.path)")
            case let .failure(error): print("ANIMATION_TESTING_ERROR \(error)")
            }
            self.runner = nil
        }
    }
}

enum AnimationScenario: String, CaseIterable {
    case openConversation = "open-conversation"
    case openThenClose = "open-then-close"
    case switchDuringOpen = "switch-during-open"
    case rotateDuringOpen = "rotate-during-open"
    case typeDraft = "type-draft"
    case openScrub = "open-scrub"
    case openScrubCurved = "open-scrub-curved"
    case openReverse = "open-reverse"

    /// The interruption arrives 120 ms into the 300 ms open animation.
    static let interruption: TimeInterval = 0.12

    @MainActor
    func steps(chat: ChatSplitViewController, window: UIWindow, probe: AnimationProbe, folder: URL) -> [ScenarioRunner.Step] {
        let open = ScenarioRunner.Step("select Alex Morgan", at: 0) { chat.toggleRowForTesting(0) }
        func driven(_ mode: PropertyAnimatorDriver.Mode) -> [ScenarioRunner.Step] {
            [.init("select Alex Morgan with a driven animator", at: 0) {
                let driver = PropertyAnimatorDriver(
                    name: "transition.open", mode: mode, instrumentation: AppInstrumentation.shared, probe: probe
                )
                AppInstrumentation.animators.claim("transition.open", by: driver)
                chat.toggleRowForTesting(0)
            }]
        }
        let fractions: [CGFloat] = [0, 0.25, 0.5, 0.75, 1]
        switch self {
        case .openScrub:
            return driven(.scrub(fractions: fractions, hold: 0.3, scrubsLinearly: true))
        case .openScrubCurved:
            return driven(.scrub(fractions: fractions, hold: 0.3, scrubsLinearly: false))
        case .openReverse:
            return driven(.reverse(after: 0.12, resumeAfter: 0.08))
        case .openConversation:
            return [open]
        case .openThenClose:
            return [open, .init("deselect Alex Morgan", at: Self.interruption) { chat.toggleRowForTesting(0) }]
        case .switchDuringOpen:
            return [open, .init("select Jamie Chen", at: Self.interruption) { chat.toggleRowForTesting(1) }]
        case .rotateDuringOpen:
            // `requestGeometryUpdate` does not rotate this simulator, so the host rotates it
            // with sim-use when this request file appears. See tests/animation/run.py.
            return [open, .init("request host rotation to portrait", at: Self.interruption) {
                try? Data("rotate portrait".utf8).write(to: folder.appending(path: "host-request"))
            }]
        case .typeDraft:
            return [open] + (0..<10).map { index in
                .init("type", at: 1.0 + Double(index) * 0.05) { chat.typeForTesting("a") }
            }
        }
    }

    var end: ScenarioRunner.EndCondition {
        switch self {
        case .openConversation: .quietAfter(event: "transition.open", kind: .end, quiet: 1.0, timeout: 5)
        case .openThenClose: .quietAfter(event: "transition.sidebar", kind: .end, quiet: 1.0, timeout: 5)
        case .switchDuringOpen: .after(1.6)
        case .rotateDuringOpen: .after(3.0)
        case .typeDraft: .after(2.5)
        case .openScrub, .openScrubCurved, .openReverse:
            .quietAfter(event: "animator.completion", kind: .instant, quiet: 1.0, timeout: 6)
        }
    }

    /// Events-only runs for performance. Judged only on a physical device at normal speed;
    /// simulator traces report these checks as unsupported.
    var performanceSuite: CheckSuite {
        let device = Requirements(device: .physical, slowAnimations: .disabled, runKind: .performance)
        var instruments = device
        instruments.precondition = EventSequence([.init(InstrumentsImport.marker)])
        let open = TimeWindow(from: .event("transition.open", .begin), to: .event("transition.open", .end))
        return CheckSuite(id: rawValue + "-performance", checks: [
            Check("open-duration", requirements: device, .intervalDuration(IntervalDuration(
                name: "transition.open", maximum: AnimationThresholds.openDuration
            ))),
            Check("main-thread-during-open", requirements: device, .callbackGaps(CallbackGaps(
                window: open, maximumInterval: AnimationThresholds.callbackInterval
            ))),
            Check("sizing-work", requirements: device, .eventBudget(EventBudget(
                name: "message.size", window: .wholeTrace, maximumDuplicates: 0, minimumCount: 1
            ))),
            // Imported from an Animation Hitches recording with `animation-testing import-instruments`.
            Check("hitches-during-open", requirements: instruments, .eventBudget(EventBudget(
                name: "instruments.hitches", window: open, maximumTotalDuration: AnimationThresholds.hitchTimeDuringOpen
            ))),
            Check("hangs-during-open", requirements: instruments, .eventBudget(EventBudget(
                name: "instruments.potential-hangs", window: open, maximumTotalDuration: AnimationThresholds.hangTimeDuringOpen
            ))),
        ])
    }

    var suite: CheckSuite {
        let open = TimeWindow(from: .event("transition.open", .begin), to: .event("transition.open", .end))
        let settled = TimeWindow(from: .event("transition.open", .end, offset: 0.05), to: .traceEnd)
        switch self {
        case .openConversation:
            return CheckSuite(id: rawValue, checks: [
                Check("title-follows-pane", required: false, .relativePosition(RelativePosition(
                    subject: "title.detail", .minX, reference: "divider", .midX,
                    expected: .value(AnimationThresholds.titleOffset), tolerance: AnimationThresholds.titleStrictTolerance, window: open
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("title-within-baseline-envelope", .relativePosition(RelativePosition(
                    subject: "title.detail", .minX, reference: "divider", .midX,
                    expected: .value(AnimationThresholds.titleEnvelopeCenter), tolerance: AnimationThresholds.titleEnvelopeHalfWidth, window: open
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("messages-no-vertical-jump", .continuity(Continuity(
                    elements: "message.*", edge: .minY, maximumSpeed: AnimationThresholds.messageVerticalSpeed,
                    allowance: AnimationThresholds.messageVerticalAllowance,
                    window: TimeWindow(from: .event("transition.open", .begin), to: .event("transition.open", .end, offset: 0.3))
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("title-visible", .visibility(Visibility(elements: "title.detail", window: open).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("messages-visible", .visibility(Visibility(elements: "message.*", window: open).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("messages-inside-window", .visibility(Visibility(
                    elements: "message.*", window: settled, container: "window", containerAxes: .horizontal
                ))),
                Check("bubbles-no-overlap", .noOverlap(NoOverlap(
                    elements: "message.*", window: TimeWindow(from: .event("transition.open", .begin), to: .traceEnd)
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("sizing-no-repeats", .eventBudget(EventBudget(
                    name: "message.size", window: .wholeTrace, maximumDuplicates: 0, minimumCount: 1
                ))),
                Check("no-work-after-open", .quiescence(Quiescence(
                    events: ["message.size", "list.row.*"],
                    window: TimeWindow(from: .event("transition.open", .end, offset: 0.05), to: .traceEnd)
                ))),
                Check("panes-still-after-open", .quiescence(Quiescence(
                    stillElements: "message.*", tolerance: 0.5,
                    window: TimeWindow(from: .event("transition.open", .end, offset: 0.05), to: .traceEnd)
                ))),
                Check("main-thread-during-open", .callbackGaps(CallbackGaps(
                    window: open, maximumInterval: AnimationThresholds.callbackInterval
                ))),
                Check("main-thread-during-selection", required: false, .callbackGaps(CallbackGaps(
                    window: TimeWindow(from: .event("scenario.step", .instant), to: .event("transition.open", .begin, offset: 0.1)),
                    maximumInterval: AnimationThresholds.callbackInterval
                ))),
                Check("title-still-after-open", required: false, .quiescence(Quiescence(
                    stillElements: "title.detail", tolerance: 0.5,
                    window: TimeWindow(from: .event("transition.open", .end, offset: 0.05), to: .traceEnd)
                ))),
                Check("open-duration", requirements: Requirements(slowAnimations: .disabled), .intervalDuration(IntervalDuration(
                    name: "transition.open", maximum: AnimationThresholds.openDuration
                ))),
            ])
        case .openThenClose:
            return CheckSuite(id: rawValue, checks: [
                Check("closed-state", .finalState(FinalState(
                    at: .traceEnd,
                    state: [
                        "listSelection": "none", "detailConversation": "none", "conversationSelected": "false",
                        "pendingConversation": "none", "sidebar": "visible", "detailTitle": "none",
                    ],
                    // A title that cannot be found is not evidence that it is gone, so the
                    // closed title is judged from app state above.
                    elements: [ElementExpectation(id: "list", visible: true)],
                    stableFor: 0.8
                ))),
                Check("no-work-after-close", .quiescence(Quiescence(
                    events: ["message.size", "list.row.*", "transition.*"],
                    window: TimeWindow(from: .event("transition.sidebar", .end, occurrence: -1, offset: 0.05), to: .traceEnd)
                ))),
            ])
        case .switchDuringOpen:
            return CheckSuite(id: rawValue, checks: [
                Check("switched-state", .finalState(FinalState(
                    at: .traceEnd,
                    state: [
                        "listSelection": "Jamie Chen", "detailConversation": "Jamie Chen", "detailTitle": "Jamie Chen",
                        "conversationSelected": "true", "pendingConversation": "none",
                    ],
                    elements: [ElementExpectation(id: "title.detail", visible: true)],
                    stableFor: 0.8
                ))),
                Check("title-visible-after-switch", .visibility(Visibility(
                    elements: "title.detail", window: TimeWindow(from: .event("transition.open", .end, offset: 0.05), to: .traceEnd)
                ))),
            ])
        case .rotateDuringOpen:
            // Only meaningful when the rotation lands while the open is still running.
            let rotatedDuringOpen = EventSequence([
                .init("transition.open"), .init("state", ["orientation": "portrait"]), .init("transition.open"),
            ])
            return CheckSuite(id: rawValue, checks: [
                Check("conversation-kept-after-rotation", requirements: Requirements(precondition: rotatedDuringOpen), .finalState(FinalState(
                    at: .traceEnd,
                    state: ["placement": "tabBar", "compactDetail": "Alex Morgan"],
                    stableFor: 0.8
                ))),
            ])
        case .openScrub, .openScrubCurved:
            let completion = TimeWindow(from: .event("transition.open", .begin), to: .event("animator.completion", .instant))
            return CheckSuite(id: rawValue, checks: [
                Check("scrub-display-next-commit", .scrubProgress(ScrubProgress(
                    animator: "transition.open", element: "divider", edge: .midX, samplePoint: .nextCommit, tolerance: 1
                ))),
                Check("scrub-display-after-flush", required: false, .scrubProgress(ScrubProgress(
                    animator: "transition.open", element: "divider", edge: .midX, samplePoint: .afterFlush, tolerance: 1
                ))),
                Check("scrub-display-immediate", required: false, .scrubProgress(ScrubProgress(
                    animator: "transition.open", element: "divider", edge: .midX, samplePoint: .immediate, tolerance: 1
                ))),
                Check("animator-states", .eventSequence(EventSequence([
                    .init("animator.state", ["state": "active", "running": "false"]),
                    .init("animator.scrub", ["fraction": "1.0"]),
                    .init("animator.state", ["state": "stopped"]),
                    .init("animator.completion", ["position": "end"]),
                    .init("animator.state", ["state": "inactive"]),
                ]))),
                // UIKit animates the navigation title on its own clock, so the title does not
                // follow a paused or reversed animator. Reported, not required. See the README.
                Check("title-within-baseline-envelope", required: false, .relativePosition(RelativePosition(
                    subject: "title.detail", .minX, reference: "divider", .midX,
                    expected: .value(AnimationThresholds.titleEnvelopeCenter), tolerance: AnimationThresholds.titleEnvelopeHalfWidth,
                    window: completion
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("messages-no-vertical-jump", .continuity(Continuity(
                    elements: "message.*", edge: .minY, maximumSpeed: AnimationThresholds.messageVerticalSpeed,
                    allowance: AnimationThresholds.messageVerticalAllowance, window: completion
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("opened-state", .finalState(FinalState(
                    at: .traceEnd,
                    state: ["listSelection": "Alex Morgan", "detailConversation": "Alex Morgan", "conversationSelected": "true"],
                    elements: [ElementExpectation(id: "title.detail", visible: true)], stableFor: 0.8
                ))),
            ])
        case .openReverse:
            let completion = TimeWindow(from: .event("transition.open", .begin), to: .event("animator.completion", .instant))
            return CheckSuite(id: rawValue, checks: [
                Check("animator-states", .eventSequence(EventSequence([
                    .init("animator.state", ["state": "active", "running": "true", "reversed": "false"]),
                    .init("animator.reverse", ["reversed": "true"]),
                    .init("animator.state", ["state": "active", "running": "true", "reversed": "true"]),
                    .init("animator.reverse", ["reversed": "false"]),
                    .init("animator.state", ["state": "active", "running": "true", "reversed": "false"]),
                    .init("animator.completion", ["position": "end"]),
                    .init("animator.state", ["state": "inactive"]),
                ]))),
                // UIKit animates the navigation title on its own clock, so the title does not
                // follow a paused or reversed animator. Reported, not required. See the README.
                Check("title-within-baseline-envelope", required: false, .relativePosition(RelativePosition(
                    subject: "title.detail", .minX, reference: "divider", .midX,
                    expected: .value(AnimationThresholds.titleEnvelopeCenter), tolerance: AnimationThresholds.titleEnvelopeHalfWidth,
                    window: completion
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("messages-no-vertical-jump", .continuity(Continuity(
                    elements: "message.*", edge: .minY, maximumSpeed: AnimationThresholds.messageVerticalSpeed,
                    allowance: AnimationThresholds.messageVerticalAllowance, window: completion
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
                Check("opened-state", .finalState(FinalState(
                    at: .traceEnd,
                    state: ["listSelection": "Alex Morgan", "detailConversation": "Alex Morgan", "conversationSelected": "true"],
                    elements: [ElementExpectation(id: "title.detail", visible: true)], stableFor: 0.8
                ))),
            ])
        case .typeDraft:
            return CheckSuite(id: rawValue, checks: [
                Check("typing-leaves-rows-alone", .quiescence(Quiescence(
                    events: ["list.row.*", "message.size"],
                    window: TimeWindow(from: .event("scenario.step", .instant, occurrence: 1), to: .traceEnd)
                ))),
            ])
        }
    }
}

/// Thresholds derived from normal runs and defect injection. See `tests/animation/README.md`.
enum AnimationThresholds {
    /// Settled title offset from the divider.
    static let titleOffset = 20.0
    /// Strict following; the current app exceeds it (see the README).
    static let titleStrictTolerance = 3.0
    /// Normal runs span −7.1 to +38.3 pt; the envelope adds about 6 pt on each side.
    static let titleEnvelopeCenter = 15.5
    static let titleEnvelopeHalfWidth = 29.0
    /// Normal runs move messages 0 pt vertically during the open.
    static let messageVerticalSpeed = 60.0
    static let messageVerticalAllowance = 1.0
    /// Normal runs peak at 28 ms between display-link callbacks inside the open (simulator, Debug).
    static let callbackInterval = 0.05
    /// Normal runs take 363–391 ms with Slow Animations disabled.
    static let openDuration = 0.5
    /// Selection work delays the first sample after the open begins: 58–84 ms in the Debug
    /// simulator and 31–35 ms on device in Release. Interior gaps keep the 50 ms default;
    /// normal runs peak at 29 ms, and the main-thread-delay defect leaves 125–153 ms.
    static let leadingSampleDelay = 0.1
    /// Total hitch time Instruments may report inside the open on device.
    static let hitchTimeDuringOpen = 0.0
    /// Hang time inside the open on device. The selection hang starts about 45 ms before the
    /// open and overlaps its first 30–33 ms in normal runs; the main-thread-delay defect adds a
    /// 121 ms hang, for 152–156 ms in total.
    static let hangTimeDuringOpen = 0.08
}

#if ANIMATION_TESTING_DEFECTS
/// Experimental defects for validating the checks. Compiled only with the
/// `ANIMATION_TESTING_DEFECTS` condition and selected with `ANIMATION_TESTING_DEFECT`.
@MainActor
enum ExperimentalDefects {
    static let active = ProcessInfo.processInfo.environment["ANIMATION_TESTING_DEFECT"]
    private static var paneHistory: [CGFloat] = []

    /// `title-lag`: aligns the title with where the pane was two frames earlier.
    static func titlePaneX(_ x: CGFloat) -> CGFloat {
        guard active == "title-lag" else { return x }
        paneHistory.append(x)
        if paneHistory.count > 3 { paneHistory.removeFirst() }
        return paneHistory.first ?? x
    }

    static func didBeginOpening(messages: ChatMessagesViewController) {
        paneHistory = []
        switch active {
        case "message-jump":
            // Shift the message layers 24 pt down for 50 ms in the middle of the slide.
            Task {
                try? await Task.sleep(for: .seconds(0.12))
                messages.view.layer.sublayerTransform = CATransform3DMakeTranslation(0, 24, 0)
                try? await Task.sleep(for: .seconds(0.05))
                messages.view.layer.sublayerTransform = CATransform3DIdentity
            }
        case "main-thread-delay":
            Task {
                try? await Task.sleep(for: .seconds(0.1))
                blockMainThread(for: 0.12)
            }
        default:
            break
        }
    }

    /// Blocks the main thread on purpose, outside any asynchronous context.
    private static func blockMainThread(for seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    static func didFinishOpening(messages: ChatMessagesViewController, reselect: () -> Void) {
        switch active {
        case "duplicate-sizing":
            messages.collectionView.collectionViewLayout.invalidateLayout()
            messages.collectionView.layoutIfNeeded()
        case "stale-completion":
            reselect()
        default:
            break
        }
    }
}
#endif
