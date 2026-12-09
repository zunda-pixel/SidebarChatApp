import AnimationTesting
import MachO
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

    /// Exposed only for an explicitly requested Debug UI-test run; it draws no pixels.
    private static func resultView(in window: UIWindow) -> UILabel? {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["ANIMATION_TESTING_UI_RESULTS"] == "1" else { return nil }
        let label = UILabel(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        label.backgroundColor = .clear
        label.textColor = .clear
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = AnimationTestingUIResult.identifier
        label.accessibilityLabel = "Animation Testing running"
        window.addSubview(label)
        return label
        #else
        return nil
        #endif
    }

    private static func publish(_ result: AnimationTestingUIResult, to label: UILabel?) {
        guard let label else { return }
        do { label.accessibilityValue = try result.accessibilityValue() }
        catch { label.accessibilityValue = "Could not encode UI test result: \(error)" }
        label.accessibilityLabel = AnimationTestingUIResult.readyLabel
    }
    /// With Slow Animations, the host stretches the scenario's timeline by the same factor.
    private static let timeScale =
        ProcessInfo.processInfo.environment["ANIMATION_TESTING_TIME_SCALE"].flatMap(Double.init) ?? 1

    static func startIfRequested(in window: UIWindow) {
        let environment = ProcessInfo.processInfo.environment
        guard let id = environment["ANIMATION_TESTING_SCENARIO"], let scenario = AnimationScenario(rawValue: id) else { return }
        let performance = environment["ANIMATION_TESTING_RUN"] == "performance"
        let cadenceOnly = environment["ANIMATION_TESTING_RUN"] == "cadence"
        let folder = FileManager.default.temporaryDirectory.appending(path: "AnimationTesting")
        try? FileManager.default.removeItem(at: folder)
        guard let tabs = window.rootViewController as? UITabBarController else { return }
        tabs.selectedTab = tabs.tabs.first { $0.identifier == "chat" }
        // The scenarios open the first conversation from the full-width list.
        if tabs.sidebar.preferredPlacement != .tabBar {
            tabs.sidebar.isHidden = true
        }
        // Let the launch and tab change settle before the scenario starts.
        let start: @MainActor () -> Void = {
            Task {
                let delay = environment["ANIMATION_TESTING_UI_AUTOSTART"] == "1"
                    ? AnimationMeasurements.nativeStartupDelay : 1.5
                try? await Task.sleep(for: .seconds(delay * timeScale))
                guard let chatTab = tabs.selectedViewController as? ChatTabViewController else { return }
                run(scenario, chatTab: chatTab, window: window, folder: folder, performance: performance, cadenceOnly: cadenceOnly)
            }
        }
        #if DEBUG
        if environment["ANIMATION_TESTING_UI_RESULTS"] == "1",
           environment["ANIMATION_TESTING_UI_AUTOSTART"] != "1" {
            // Launch/AX queries must finish before sampling. The UI test reads this
            // budget once, starts the run, then makes no AX requests until it ends.
            let captureLimit: TimeInterval
            switch scenario.end {
            case let .after(time): captureLimit = time
            case let .quietAfter(_, _, _, timeout): captureLimit = timeout
            }
            let button = UIButton(type: .system)
            button.setTitle("Run animation", for: .normal)
            button.accessibilityIdentifier = "animation-testing-start"
            button.accessibilityValue = "\((1.5 + captureLimit) * timeScale + 2)"
            button.frame = CGRect(x: 20, y: 20, width: 140, height: 44)
            button.backgroundColor = .systemBackground
            button.addAction(UIAction { [weak button] _ in
                button?.removeFromSuperview()
                start()
            }, for: .touchUpInside)
            window.addSubview(button)
            return
        }
        #endif
        start()
    }

    private static func run(_ scenario: AnimationScenario, chatTab: ChatTabViewController, window: UIWindow, folder: URL, performance: Bool, cadenceOnly: Bool) {
        let diagnostics = (0..<_dyld_image_count()).compactMap { index -> String? in
            guard let name = _dyld_get_image_name(index) else { return nil }
            let library = String(cString: name).split(separator: "/").last.map(String.init)
            return library == "libMainThreadChecker.dylib" || library == "libRPAC.dylib" ? library : nil
        }.sorted()
        var parameters = ["defect": "none", "runtimeDiagnostics": diagnostics.isEmpty ? "none" : diagnostics.joined(separator: ",")]
        parameters["measurementMode"] = performance ? "performance" : cadenceOnly ? "cadence" : "geometry"
        parameters["timeScale"] = String(timeScale)
        var configuration = "Release"
        #if DEBUG
        configuration = "Debug"
        #endif
        #if ANIMATION_TESTING_DEFECTS
        configuration += "+experimental-defects"
        parameters["defect"] = ExperimentalDefects.active ?? "none"
        #endif
        let resultView = resultView(in: window)
        let suite = performance ? scenario.performanceSuite : cadenceOnly ? AnimationMeasurements.callbackSuite(from: scenario.suite) : scenario.suite
        let probe = AnimationProbe(
            scenario: ScenarioRecord(id: scenario.rawValue, driver: "in-process", parameters: parameters),
            configuration: .init(samplesGeometry: !performance && !cadenceOnly, buildConfiguration: configuration)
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
        let steps = scenario.steps(chat: chat, window: window, probe: probe, folder: folder).map {
            ScenarioRunner.Step($0.action, at: $0.at * timeScale, perform: $0.perform)
        }
        let end: ScenarioRunner.EndCondition = switch scenario.end {
        case let .after(time): .after(time * timeScale)
        case let .quietAfter(event, kind, quiet, timeout):
            .quietAfter(event: event, kind: kind, quiet: quiet, timeout: timeout * timeScale)
        }
        let runner = ScenarioRunner(
            probe: probe, instrumentation: AppInstrumentation.shared, steps: steps, end: end,
            output: folder.appending(path: "\(scenario.rawValue).json")
        )
        self.runner = runner
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try encoder.encode(suite).write(to: folder.appending(path: "\(scenario.rawValue).suite.json"))
        } catch {
            print("ANIMATION_TESTING_ERROR \(error)")
            publish(.failed(String(describing: error)), to: resultView)
            return
        }
        runner.run(in: window) { result in
            switch result {
            case let .success(url):
                print("ANIMATION_TESTING_TRACE \(url.path)")
                do {
                    let trace = try AnimationTrace.read(from: url)
                    let resolved = MessageContinuityScopes.resolve(suite, on: trace)
                    try JSONEncoder().encode(resolved).write(to: folder.appending(path: "\(scenario.rawValue).suite.json"), options: .atomic)
                    let runID = ProcessInfo.processInfo.environment["ANIMATION_TESTING_RUN_ID"] ?? "native"
                    try Data(runID.utf8).write(to: folder.appending(path: "\(scenario.rawValue).ready"), options: .atomic)
                    publish(.completed(trace: trace, suite: resolved), to: resultView)
                } catch {
                    publish(.failed(String(describing: error)), to: resultView)
                }
            case let .failure(error):
                print("ANIMATION_TESTING_ERROR \(error)")
                publish(.failed(String(describing: error)), to: resultView)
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
    case closeThenReopen = "close-then-reopen"
    case reselectDuringClose = "reselect-during-close"
    case expandRestore = "expand-restore"
    case expandReverse = "expand-reverse"
    case expandRestoreAtOldest = "expand-restore-at-oldest"
    case expandRestoreInHistory = "expand-restore-in-history"
    case sendMessage = "send-message"
    case contactTitle = "contact-title"
    case contactTitleExpanded = "contact-title-expanded"

    /// Later steps start once the open has settled.
    static let settled: TimeInterval = 1.5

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
        case .contactTitle, .contactTitleExpanded:
            let expanded = self == .contactTitleExpanded
            let setup: [ScenarioRunner.Step] = expanded
                ? [open, .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() }]
                : [open]
            let opening = expanded ? 2 : 1
            return setup + [
                .init("open contact", at: Double(opening) * Self.settled) { chat.toggleContactForTesting() },
                .init("close contact", at: Double(opening) * Self.settled + 2.0) { chat.toggleContactForTesting() },
            ]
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
        case .closeThenReopen:
            return [
                open,
                .init("deselect Alex Morgan", at: Self.settled) { chat.toggleRowForTesting(0) },
                .init("select Alex Morgan again", at: 2 * Self.settled) { chat.toggleRowForTesting(0) },
            ]
        case .reselectDuringClose:
            return [
                open,
                .init("deselect Alex Morgan", at: Self.settled) { chat.toggleRowForTesting(0) },
                .init("select Jamie Chen", at: Self.settled + Self.interruption) { chat.toggleRowForTesting(1) },
            ]
        case .expandRestore:
            return [
                open,
                .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() },
                .init("restore", at: 2 * Self.settled) { chat.toggleDetailSizeForTesting() },
            ]
        case .expandRestoreInHistory:
            return [
                open,
                .init("scroll back to message 21", at: 1.0) { chat.scrollMessagesForTesting(toMessageAt: 21) },
                .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() },
                .init("restore", at: 2 * Self.settled) { chat.toggleDetailSizeForTesting() },
            ]
        case .expandRestoreAtOldest:
            return [
                open,
                .init("scroll to the oldest message", at: 1.0) { chat.scrollMessagesToOldestForTesting() },
                .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() },
                .init("restore", at: 2 * Self.settled) { chat.toggleDetailSizeForTesting() },
            ]
        case .expandReverse:
            return [
                open,
                .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() },
                .init("restore", at: Self.settled + Self.interruption) { chat.toggleDetailSizeForTesting() },
            ]
        case .sendMessage:
            return [
                open,
                .init("type", at: Self.settled) { chat.typeForTesting("On my way") },
                .init("send", at: Self.settled + 0.2) { chat.sendForTesting() },
            ]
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
        case .closeThenReopen: .after(2 * Self.settled + 1.6)
        case .reselectDuringClose, .expandReverse, .sendMessage: .after(Self.settled + 1.8)
        case .contactTitle, .contactTitleExpanded:
            .after((self == .contactTitleExpanded ? 2 : 1) * Self.settled + 4.0)
        case .expandRestore, .expandRestoreAtOldest, .expandRestoreInHistory: .after(2 * Self.settled + 1.4)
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
        case .contactTitle, .contactTitleExpanded:
            let expanded = self == .contactTitleExpanded
            let opening = expanded ? 2 : 1
            let closing = opening + 1
            // Measure the real native-host handoff, independently of column-swap cost
            // and animation speed. The frame after reparenting is part of each window.
            let windows: [(String, TimeWindow)] = (0...1).map { occurrence in
                (occurrence == 0 ? "opening" : "closing", TimeWindow(
                    from: .event("title.hostRestore", .begin, occurrence: occurrence, offset: -0.05),
                    to: .event("title.hostRestore", .end, occurrence: occurrence, offset: 0.8)
                ))
            }
            let states = [
                Check("contact-opened", .finalState(FinalState(
                    at: Self.step(closing, offset: -0.05), state: ["contactShown": "true", "titleAlignmentActive": "false"], stableFor: 0.3
                ))),
                Check("contact-closed", .finalState(FinalState(
                    at: .traceEnd, state: Self.openedState("Alex Morgan", expanded: expanded).merging(["contactShown": "false", "titleAlignmentActive": "false"]) { $1 },
                    stableFor: 0.8
                ))),
            ]
            return CheckSuite(id: rawValue, checks: states + windows.flatMap { phase, window in [
                Check("latest-message-keeps-composer-gap-\(phase)", .relativePosition(RelativePosition(
                    subject: "message.\(AnimationThresholds.sampleMessageCount - 1)", .maxY,
                    reference: "composer", .minY, expected: .value(-16), tolerance: 1,
                    window: window
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap))),
                Check("title-leading-\(phase)", .relativePosition(RelativePosition(
                    subject: "title.detail", .minX, reference: "detail", .minX,
                    expected: .value(20), tolerance: 0.15, window: window
                ))),
                Check("title-top-\(phase)", .relativePosition(RelativePosition(
                    subject: "title.detail", .minY, reference: "detail", .minY,
                    expected: .value(24), tolerance: 0.15, window: window
                ))),
                Check("title-content-\(phase)", .relativePosition(RelativePosition(
                    subject: "title.content", .minX, reference: "title.detail", .minX,
                    expected: .value(6), tolerance: 0.15, window: window
                ))),
            ] })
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
                Check("main-thread-during-selection", .callbackGaps(CallbackGaps(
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
            ] + Self.drivenOpenChecks)
        case .openReverse:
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
            ] + Self.drivenOpenChecks)
        case .closeThenReopen:
            let closing = TimeWindow(from: .event("transition.sidebar", .begin), to: .event("transition.sidebar", .end))
            let reopening = TimeWindow(
                from: .event("transition.sidebar", .begin, occurrence: 1), to: .event("transition.sidebar", .end, occurrence: 1)
            )
            let reopened = TimeWindow(from: .event("transition.sidebar", .end, occurrence: 1, offset: 0.05), to: .traceEnd)
            return CheckSuite(id: rawValue, checks: [
                Check("closed-state", .finalState(FinalState(
                    at: Self.step(2, offset: -0.05), state: Self.closedState,
                    elements: [ElementExpectation(id: "list", visible: true),
                               ElementExpectation(id: "divider", visible: false)], stableFor: 0.5
                ))),
                Check("reopened-state", .finalState(FinalState(
                    at: .traceEnd, state: Self.openedState("Alex Morgan"),
                    elements: [ElementExpectation(id: "title.detail", visible: true),
                               ElementExpectation(id: "divider", visible: true)], stableFor: 0.8
                ))),
                Self.noVerticalJump("messages-no-vertical-jump-closing", closing, leadingGap: AnimationThresholds.sidebarLeadingSampleDelay),
                Self.noVerticalJump("messages-no-vertical-jump-reopening", reopening, leadingGap: AnimationThresholds.sidebarLeadingSampleDelay),
                Check("list-title-visible-closing", .visibility(Visibility(elements: "title.list", window: closing)
                    .sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))),
                Check("list-title-visible-reopening", .visibility(Visibility(elements: "title.list", window: reopening)
                    .sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))),
                Check("title-visible-reopening", .visibility(Visibility(elements: "title.detail", window: reopening)
                    .sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))),
                Check("divider-visible-reopening", .visibility(Visibility(elements: "divider", window: reopening)
                    .sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))),
                Check("bubbles-no-overlap", .noOverlap(NoOverlap(
                    elements: "message.*", window: TimeWindow(from: reopening.start, to: .traceEnd)
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))),
                Check("sizing-no-repeats", .eventBudget(EventBudget(
                    name: "message.size", window: .wholeTrace, maximumDuplicates: 0, minimumCount: 1
                ))),
                Self.sizingBudget(84),
                Check("no-work-after-reopen", .quiescence(Quiescence(events: ["message.size", "list.row.*"], window: reopened))),
                Check("panes-still-after-reopen", .quiescence(Quiescence(
                    stillElements: "message.*", tolerance: 0.5, window: reopened
                ))),
            ])
        case .reselectDuringClose:
            let last = TimeWindow(from: .event("transition.sidebar", .end, occurrence: -1, offset: 0.05), to: .traceEnd)
            // Deselecting and reselecting block the main thread back to back, so the reversal is
            // observed from the second sidebar change.
            let reversing = TimeWindow(from: .event("transition.sidebar", .begin, occurrence: 1), to: .traceEnd)
            return CheckSuite(id: rawValue, checks: [
                Check("reselected-state", .finalState(FinalState(
                    at: .traceEnd, state: Self.openedState("Jamie Chen"),
                    elements: [ElementExpectation(id: "title.detail", visible: true),
                               ElementExpectation(id: "divider", visible: true)], stableFor: 0.8
                ))),
                Check("divider-visible-reversing", .visibility(Visibility(elements: "divider", window: reversing)
                    .sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))),
                Self.noVerticalJump("messages-no-vertical-jump", reversing, leadingGap: AnimationThresholds.sidebarLeadingSampleDelay),
                Check("list-title-visible", .visibility(Visibility(
                    elements: "title.list", window: reversing
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))),
                Check("bubbles-no-overlap", .noOverlap(NoOverlap(elements: "message.*", window: last))),
                Check("messages-inside-window", .visibility(Visibility(
                    elements: "message.*", window: last, container: "window", containerAxes: .horizontal
                ))),
                Self.sizingBudget(252),
                Check("no-work-after-reselect", .quiescence(Quiescence(events: ["message.size", "list.row.*"], window: last))),
                Check("panes-still-after-reselect", .quiescence(Quiescence(
                    stillElements: "message.*", tolerance: 0.5, window: last
                ))),
            ])
        case .expandRestore:
            let expanding = TimeWindow(from: .event("transition.detailSize", .begin), to: .event("transition.detailSize", .end))
            let restoring = TimeWindow(
                from: .event("transition.detailSize", .begin, occurrence: 1), to: .event("transition.detailSize", .end, occurrence: 1)
            )
            let resizing = TimeWindow(from: expanding.start, to: .traceEnd)
            let restored = TimeWindow(from: .event("transition.detailSize", .end, occurrence: 1, offset: 0.05), to: .traceEnd)
            return CheckSuite(id: rawValue, checks: [
                Check("expanded-state", .finalState(FinalState(
                    at: Self.step(2, offset: -0.05), state: Self.openedState("Alex Morgan", expanded: true), stableFor: 0.5
                ))),
                Check("restored-state", .finalState(FinalState(
                    at: .traceEnd, state: Self.openedState("Alex Morgan"),
                    elements: [ElementExpectation(id: "title.detail", visible: true), ElementExpectation(id: "list", visible: true)],
                    stableFor: 0.8
                ))),
                // Wider bubbles need fewer lines. The rows close up and open again with the pane,
                // without a step when the resize starts or ends.
                Self.noVerticalJump(
                    "messages-no-vertical-jump-expanding", TimeWindow(from: expanding.start, to: Self.step(2, offset: -0.05)),
                    speed: AnimationThresholds.resizeVerticalSpeed, interiorGap: AnimationThresholds.resizeSampleGap
                ),
                Self.noVerticalJump(
                    "messages-no-vertical-jump-restoring", TimeWindow(from: Self.step(2, offset: -0.05), to: .traceEnd),
                    speed: AnimationThresholds.resizeVerticalSpeed, interiorGap: AnimationThresholds.resizeSampleGap
                ),
                Check("text-fits-its-bubble", .eventBudget(EventBudget(
                    name: "message.text.clipped", window: .wholeTrace, maximumCount: 0
                ))),
                // Message 25 wraps onto two lines in the split layout and fits on one when expanded.
                Self.sidePadding("text-leading-padding", .minX, AnimationThresholds.bubbleTextInset, resizing),
                Self.sidePadding("text-trailing-padding", .maxX, -AnimationThresholds.bubbleTextInset, resizing),
                Check("rows-follow-the-resize", .continuity(Continuity(
                    elements: "message.*", edge: .height, maximumSpeed: AnimationThresholds.resizeVerticalSpeed,
                    allowance: AnimationThresholds.messageVerticalAllowance, window: resizing
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap))),
                Check("title-visible", .visibility(Visibility(elements: "title.detail", window: resizing)
                    .sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap))),
                Check("messages-visible", .visibility(Visibility(elements: "message.*", window: resizing)
                    .sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap))),
                Check("messages-inside-window", .visibility(Visibility(
                    elements: "message.*", window: resizing, container: "window", containerAxes: .horizontal
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap))),
                Check("bubbles-no-overlap", .noOverlap(NoOverlap(elements: "message.*", window: resizing)
                    .sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap))),
                Check("bubbles-no-overlap-expanded", .noOverlap(NoOverlap(
                    elements: "message.*",
                    window: TimeWindow(from: .event("transition.detailSize", .end, offset: 0.05), to: Self.step(2, offset: -0.05))
                ))),
                Check("bubbles-no-overlap-restored", .noOverlap(NoOverlap(elements: "message.*", window: restored))),
                Self.sizingBudget(168),
                Check("panes-still-after-restore", .quiescence(Quiescence(
                    stillElements: "message.*", tolerance: 0.5, window: restored
                ))),
                Check("no-work-after-restore", .quiescence(Quiescence(events: ["message.size", "list.row.*"], window: restored))),
            ])
        case .expandRestoreInHistory:
            // Message 21 is the row above the composer. Newer rows under the composer change height,
            // and the row being read stays where it is.
            func rowInPlace(_ id: String, from start: TimeAnchor, to end: TimeAnchor) -> Check {
                Check(id, .relativePosition(RelativePosition(
                    subject: "message.21", .maxY, reference: "composer", .minY,
                    expected: .value(AnimationThresholds.readingRowAboveComposer), tolerance: 1.5,
                    window: TimeWindow(from: start, to: end)
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap)))
            }
            return CheckSuite(id: rawValue, checks: [
                Check("restored-state", .finalState(FinalState(
                    at: .traceEnd, state: Self.openedState("Alex Morgan"),
                    elements: [ElementExpectation(id: "title.detail", visible: true)], stableFor: 0.8
                ))),
                rowInPlace("reading-row-in-place-before", from: Self.step(1, offset: 0.2), to: Self.step(2, offset: -0.05)),
                rowInPlace("reading-row-in-place-resizing", from: Self.step(2), to: .traceEnd),
                Check("text-fits-its-bubble", .eventBudget(EventBudget(
                    name: "message.text.clipped", window: .wholeTrace, maximumCount: 0
                ))),
            ])
        case .expandRestoreAtOldest:
            // The oldest message stays below the title before, during and after the resize.
            func oldestInPlace(_ id: String, from start: TimeAnchor, to end: TimeAnchor) -> Check {
                Check(id, .relativePosition(RelativePosition(
                    subject: "message.0", .minY, reference: "title.detail", .maxY,
                    expected: .value(AnimationThresholds.oldestMessageBelowTitle), tolerance: 1,
                    window: TimeWindow(from: start, to: end)
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap)))
            }
            func noJump(_ elements: String, required: Bool = true) -> Check {
                Self.noVerticalJump(
                    "no-vertical-jump-\(elements)", TimeWindow(from: Self.step(2, offset: -0.05), to: .traceEnd),
                    elements: elements, required: required,
                    speed: AnimationThresholds.resizeVerticalSpeed, interiorGap: AnimationThresholds.resizeSampleGap
                )
            }
            return CheckSuite(id: rawValue, checks: [
                Check("restored-state", .finalState(FinalState(
                    at: .traceEnd, state: Self.openedState("Alex Morgan"),
                    elements: [ElementExpectation(id: "title.detail", visible: true)], stableFor: 0.8
                ))),
                oldestInPlace("oldest-message-in-place-before", from: Self.step(1, offset: 0.2), to: Self.step(2, offset: -0.05)),
                oldestInPlace("oldest-message-in-place-resizing", from: Self.step(2), to: .traceEnd),
                // The long third message, a row in the middle and one above the composer.
                noJump("message.2"), noJump("message.4"), noJump("message.9"),
                // New rows have UIKit display lifetimes shorter than the complete resize scenario.
                noJump("message.*"),
                Check("text-fits-its-bubble", .eventBudget(EventBudget(
                    name: "message.text.clipped", window: .wholeTrace, maximumCount: 0
                ))),
            ])
        case .expandReverse:
            let last = TimeWindow(from: .event("transition.detailSize", .end, occurrence: -1, offset: 0.05), to: .traceEnd)
            return CheckSuite(id: rawValue, checks: [
                Check("restored-state", .finalState(FinalState(
                    at: .traceEnd, state: Self.openedState("Alex Morgan"),
                    elements: [ElementExpectation(id: "title.detail", visible: true), ElementExpectation(id: "list", visible: true)],
                    stableFor: 0.8
                ))),
                Self.noVerticalJump(
                    "messages-no-vertical-jump", TimeWindow(from: Self.step(1), to: .traceEnd),
                    speed: AnimationThresholds.resizeVerticalSpeed, interiorGap: AnimationThresholds.resizeSampleGap
                ),
                Check("text-fits-its-bubble", .eventBudget(EventBudget(
                    name: "message.text.clipped", window: .wholeTrace, maximumCount: 0
                ))),
                // The rows take their new heights when a resize starts, so the reversal measures them again.
                Self.sizingBudget(168),
                Check("messages-inside-window", .visibility(Visibility(
                    elements: "message.*", window: TimeWindow(from: Self.step(1), to: .traceEnd),
                    container: "window", containerAxes: .horizontal
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap))),
                Check("bubbles-no-overlap", .noOverlap(NoOverlap(elements: "message.*", window: last))),
                Check("panes-still-after-restore", .quiescence(Quiescence(
                    stillElements: "message.*", tolerance: 0.5, window: last
                ))),
            ])
        case .sendMessage:
            let sending = TimeWindow(from: .event("message.send", .instant), to: .traceEnd)
            let sent = TimeWindow(from: .event("message.send", .instant, offset: 1.2), to: .traceEnd)
            return CheckSuite(id: rawValue, checks: [
                Check("sent-state", .finalState(FinalState(
                    at: .traceEnd, state: Self.openedState("Alex Morgan").merging(["messages": "\(AnimationThresholds.sampleMessageCount + 1)"]) { $1 },
                    stableFor: 0.8
                ))),
                Check("bubbles-no-overlap", .noOverlap(NoOverlap(elements: "message.*", window: sent))),
                // The newest bubbles stay on screen throughout; older ones scroll out as the new one arrives.
                Check("messages-move-smoothly", .continuity(Continuity(
                    elements: "message.2*", edge: .minY, maximumSpeed: AnimationThresholds.sendVerticalSpeed,
                    allowance: AnimationThresholds.messageVerticalAllowance, window: sending, minimumCoverage: 0.5
                ))),
                Self.sizingBudget(57),
                Check("messages-inside-window", .visibility(Visibility(
                    elements: "message.*", window: sent, container: "window", containerAxes: .horizontal
                ))),
                Check("composer-still", .quiescence(Quiescence(stillElements: "composer", tolerance: 0.5, window: sending))),
                Check("panes-still-after-send", .quiescence(Quiescence(stillElements: "message.*", tolerance: 0.5, window: sent))),
                Check("no-list-work-after-send", .quiescence(Quiescence(events: ["list.row.*"], window: sent))),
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

extension AnimationScenario {
    fileprivate static func step(_ index: Int, offset: Double = 0) -> TimeAnchor {
        .event("scenario.step", .instant, occurrence: index, offset: offset)
    }

    fileprivate static let closedState = [
        "listSelection": "none", "detailConversation": "none", "conversationSelected": "false",
        "pendingConversation": "none", "sidebar": "visible", "detailTitle": "none", "detailExpanded": "false",
    ]

    fileprivate static func openedState(_ title: String, expanded: Bool = false) -> [String: String] {
        [
            "listSelection": title, "detailConversation": title, "detailTitle": title, "conversationSelected": "true",
            "pendingConversation": "none", "sidebar": "hidden", "detailExpanded": "\(expanded)",
        ]
    }

    fileprivate static func noVerticalJump(
        _ id: String, _ window: TimeWindow, elements: String = "message.*", required: Bool = true,
        speed: Double = AnimationThresholds.messageVerticalSpeed,
        allowance: Double = AnimationThresholds.messageVerticalAllowance,
        leadingGap: Double = AnimationThresholds.leadingSampleDelay, interiorGap: Double? = nil
    ) -> Check {
        Check(id, required: required, .continuity(Continuity(
            elements: ElementSelector(elements), edge: .minY, maximumSpeed: speed, allowance: allowance, window: window
        ).sampling(leadingGap: leadingGap, interiorGap: interiorGap)))
    }

    /// The text of the reflowing sample message keeps its distance from its bubble's edge.
    fileprivate static func sidePadding(_ id: String, _ edge: Edge, _ expected: Double, _ window: TimeWindow) -> Check {
        Check(id, .relativePosition(RelativePosition(
            subject: "text.25", edge, reference: "message.25", edge, expected: .value(expected), tolerance: 1, window: window
        ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay, interiorGap: AnimationThresholds.resizeSampleGap)))
    }

    /// Checks shared by the scenarios that drive the open animator.
    fileprivate static var drivenOpenChecks: [Check] {
        let completion = TimeWindow(from: .event("transition.open", .begin), to: .event("animator.completion", .instant))
        return [
            // UIKit animates the navigation title on its own clock, so the title does not
            // follow a paused or reversed animator. Reported, not required. See the README.
            Check("title-within-baseline-envelope", required: false, .relativePosition(RelativePosition(
                subject: "title.detail", .minX, reference: "divider", .midX,
                expected: .value(AnimationThresholds.titleEnvelopeCenter), tolerance: AnimationThresholds.titleEnvelopeHalfWidth,
                window: completion
            ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))),
            noVerticalJump("messages-no-vertical-jump", completion),
            Check("opened-state", .finalState(FinalState(
                at: .traceEnd, state: openedState("Alex Morgan"),
                elements: [ElementExpectation(id: "title.detail", visible: true)], stableFor: 0.8
            ))),
        ]
    }

    /// Message measurements are deterministic for a scenario, so more of them means an added layout pass.
    fileprivate static func sizingBudget(_ count: Int) -> Check {
        Check("sizing-within-baseline", .eventBudget(EventBudget(
            name: "message.size", window: .wholeTrace, maximumCount: count, minimumCount: 1
        )))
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
    /// Deselecting blocks the main thread for 116–164 ms as the sidebar starts to move (Debug simulator).
    static let sidebarLeadingSampleDelay = 0.25
    /// Resizing the detail leaves up to 85 ms without a sample as each resize starts.
    static let resizeSampleGap = 0.12
    /// Distance from the composer's top edge up to the bottom of the row scrolled to in history.
    static let readingRowAboveComposer = -10.0
    /// Distance from the detail title's bottom edge to the oldest bubble when scrolled to it.
    static let oldestMessageBelowTitle = 39.7
    /// Space between a bubble's side edges and its text.
    static let bubbleTextInset = 14.0
    /// Rows move 22 pt with the 0.3 s resize, about 140 pt/s at its fastest. A 22 pt step in one
    /// sample still exceeds this.
    static let resizeVerticalSpeed = 400.0
    /// Messages in the sample Alex Morgan conversation.
    static let sampleMessageCount = 28
    /// Bubbles rise by one row during the 0.5 s send spring, at up to 390 pt/s in normal runs. A late
    /// sample doubles the apparent speed; an insertion jump of a 46 pt row still exceeds this.
    static let sendVerticalSpeed = 1200.0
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
            messages.discardMeasurementsForTesting()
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
