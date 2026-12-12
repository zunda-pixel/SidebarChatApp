import AnimationTesting
import AnimationTestingSwiftTesting
import AnimationTestingUIAutomation
import Foundation
import QuartzCore
import Testing
import XCUIAutomation

/// One serialized owner for the app and hinge, including all parameterized cases.
@Suite(.serialized, UITestDeviceTrait())
@MainActor
struct AnimationIntegrationTests {
    private let timeout: TimeInterval = 20
    static let measurementLoggingMode = "disable"

    @Test(arguments: [
        "open-conversation",
        "switch-during-open",
        "contact-title",
        "contact-title-expanded",
        "reselect-during-close"
    ])
    func testLandscapeRecordedAnimations(_ scenario: String) async throws {
        try await checkRecordedAnimation(scenario)
    }

    @Test
    func testLandscapeSelectMotionDuringDeselect() async throws {
        try await checkRecordedAnimation("close-then-reopen")
    }

    @Test
    func testLandscapeOldestMessageDuringResize() async throws {
        try await checkRecordedAnimation("expand-restore-at-oldest")
    }

    @Test
    func testLandscapeMessageDisplayLifetimes() throws {
        try MessageContinuityFixtures.verify()
    }

    @Test
    func testLandscapeMeasurementSeparation() throws {
        try MessageContinuityFixtures.verifyMeasurementSeparation()
    }

    private enum CaptureFailure: Error { case failed(String) }

    func captureRecordedAnimation(
        _ scenario: String,
        cadence: Bool = false,
        defect: String? = nil
    ) async throws -> (AnimationTrace, CheckSuite) {
        let app = UITestAppConfiguration.application()
        // XCTest's mirrored UIKit accessibility logs synchronously block animation callbacks.
        // Measure the in-process trace without that logging cost; keep every suite check active.
        app.launchEnvironment["OS_ACTIVITY_MODE"] = Self.measurementLoggingMode
        Attachment.record(
            Data("OS_ACTIVITY_MODE=\(Self.measurementLoggingMode); in-process events and criteria unchanged".utf8),
            named: cadence ? "cadence-measurement-environment.txt" : "measurement-environment.txt"
        )
        app.launchEnvironment["ANIMATION_TESTING_SCENARIO"] = scenario
        app.launchEnvironment["ANIMATION_TESTING_UI_RESULTS"] = "1"
        app.launchEnvironment["ANIMATION_TESTING_UI_AUTOSTART"] = "1"
        app.launchEnvironment["ANIMATION_TESTING_RUN"] = cadence ? "cadence" : "geometry"
        app.launchEnvironment["ANIMATION_TESTING_DEFECT"] = defect
        app.launch()
        defer { app.terminate() }
        let launchReturned = CACurrentMediaTime()
        // Even the start-button tap and its implicit idle wait activate AX observation.
        // Autostart after launch settles, and first read AX only after capture ends.
        try await Task.sleep(for: .seconds(AnimationMeasurements.nativeReadDelay))
        let firstQuery = CACurrentMediaTime()
        let window = app.windows.firstMatch.frame
        try #require(
            window.width > window.height && window.height >= 600,
            "Use the inner display in landscape"
        )
        let result = app.staticTexts[AnimationTestingUIResult.identifier]
        try #require(
            result.waitForExistence(timeout: timeout),
            "Publish the production probe result"
        )
        try #require(result.wait(
            for: \.label,
            toEqual: AnimationTestingUIResult.readyLabel,
            timeout: timeout
        ))
        let payload = try #require(result.value as? String)
        switch try AnimationTestingUIResult.decode(payload) {
        case let .completed(trace, suite):
            #expect(
                trace.origin >= launchReturned,
                "Begin sampling after XCTest launch monitoring returns"
            )
            let finished = try #require(trace.finishTime)
            #expect(
                trace.origin + finished <= firstQuery,
                "Finish sampling before the first AX query"
            )
            #expect(trace.scenario.id == scenario)
            #expect(trace.scenario.parameters["runtimeDiagnostics"] == "none")
            #expect(
                trace.scenario.parameters["measurementMode"] == (cadence ? "cadence" : "geometry")
            )
            #expect(trace.scenario.parameters["defect"] == (defect ?? "none"))
            #expect(!trace.frames.isEmpty)
            #expect(!suite.checks.isEmpty)
            let prefix = cadence ? "\(scenario)-cadence" : scenario
            Attachment.record(try trace.encoded(), named: "\(prefix)-trace.json")
            Attachment.record(try JSONEncoder().encode(suite), named: "\(prefix)-suite.json")
            return (trace, suite)
        case let .failed(message): throw CaptureFailure.failed(message)
        }
    }

    private func checkRecordedAnimation(_ scenario: String) async throws {
        let (trace, suite) = try await captureRecordedAnimation(scenario)
        let callbacks = AnimationMeasurements.callbackSuite(from: suite)
        var cadence: AnimationTrace?
        if !callbacks.checks.isEmpty {
            let (captured, cadenceSuite) = try await captureRecordedAnimation(
                scenario,
                cadence: true
            )
            #expect(cadenceSuite == callbacks, "Keep the original callback criteria")
            cadence = captured
        }
        Attachment.record(
            try JSONEncoder().encode(Evaluator.evaluate(suite, on: trace)),
            named: "\(scenario)-geometry-report.json"
        )
        let report = try AnimationMeasurements.evaluate(suite, geometry: trace, cadence: cadence)
        let contactHandoffs = trace.events.filter {
            $0.name == ChatEvent.contactHostRestore.name && $0.kind == .begin
        }
        let expectedContactHandoffs = scenario == "contact-title" || scenario == "contact-title-expanded"
            ? 2
            : 0
        #expect(
            contactHandoffs.count == expectedContactHandoffs,
            "Keep the contact check anchors tied to its two handoffs"
        )
        if scenario == "switch-during-open" {
            let opened = try #require(trace.events.first {
                $0.name == ChatEvent.open.name && $0.kind == .end
            })
            let restorations = trace.events.filter {
                $0.name == ChatEvent.openHostRestore.name && $0.kind == .begin
            }
            #expect(restorations.count == 1)
            let restored = try #require(restorations.first)
            #expect(restored.time >= opened.time)
            let finalState = try #require(trace.events.last { $0.name == "state" })
            #expect(finalState.input[ChatStateKey.titleAlignmentActive.rawValue] == "false")
        }
        if scenario == "open-conversation" {
            let selection = try #require(
                suite.checks.first { $0.id == "main-thread-during-selection" }
            )
            #expect(selection.required)
            #expect(
                selection.kind == .callbackGaps(CallbackGaps(
                    window: TimeWindow(
                        from: .event("scenario.step", .instant),
                        to: .event(ChatEvent.open.name, .begin, offset: 0.1)
                    ),
                    maximumInterval: 0.05,
                    includesPrecedingInterval: false,
                    minimumFrames: 3
                )),
                "Preserve the original callback criterion and anchors"
            )
        }
        AnimationSwiftTesting.expectPasses(report)
        if scenario == "reselect-during-close" {
            let title = CheckSuite(
                id: "reselect-title",
                checks: [
                    Check(
                        "title-follows-reselected-pane",
                        .relativePosition(RelativePosition(
                            subject: "title.detail",
                            .minX,
                            reference: "detail",
                            .minX,
                            expected: .value(20),
                            tolerance: 3,
                            window: TimeWindow(
                                from: .event(ChatEvent.sidebar.name, .begin, occurrence: 1),
                                to: .traceEnd
                            )
                        ).sampling(leadingGap: 0.25))
                    ),
                ]
            )
            let titleReport = Evaluator.evaluate(title, on: trace)
            AnimationSwiftTesting.expectPasses(titleReport)
        }
        if scenario == "close-then-reopen" {
            let window = TimeWindow(
                from: .event(ChatEvent.sidebar.name, .begin),
                to: .event(ChatEvent.sidebar.name, .end, offset: 0.3)
            )
            let motion = CheckSuite(
                id: "select-deselect",
                checks: [
                    Check(
                        "select-follows-list-while-deselecting",
                        .relativePosition(RelativePosition(
                            subject: "select",
                            .maxX,
                            reference: "list",
                            .maxX,
                            expected: .value(-20),
                            tolerance: 1,
                            window: window
                        ).sampling(leadingGap: 0.25))
                    ),
                    Check(
                        "select-label-keeps-its-inset",
                        .relativePosition(RelativePosition(
                            subject: "select.label",
                            .maxX,
                            reference: "select",
                            .maxX,
                            expected: .value(-16),
                            tolerance: 1,
                            window: window
                        ).sampling(leadingGap: 0.25))
                    ),
                ]
            )
            AnimationSwiftTesting.expectPasses(Evaluator.evaluate(motion, on: trace))
            let divider = CheckSuite(
                id: "divider-motion",
                checks: (0...1).map { occurrence in
                    Check(
                        "divider-follows-detail-\(occurrence)",
                        .relativePosition(RelativePosition(
                            subject: "divider",
                            .maxX,
                            reference: "detail",
                            .minX,
                            expected: .value(0),
                            tolerance: 1,
                            window: TimeWindow(
                                from: .event(
                                    ChatEvent.sidebar.name,
                                    .begin,
                                    occurrence: occurrence
                                ),
                                to: .event(ChatEvent.sidebar.name, .end, occurrence: occurrence)
                            )
                        ).sampling(leadingGap: 0.25))
                    )
                }
            )
            AnimationSwiftTesting.expectPasses(Evaluator.evaluate(divider, on: trace))
            let search = CheckSuite(
                id: "search-motion",
                checks: (0...1).map { occurrence in
                    Check(
                        "search-stays-in-list-\(occurrence)",
                        .visibility(Visibility(
                            elements: "search",
                            window: TimeWindow(
                                from: .event(
                                    ChatEvent.sidebar.name,
                                    .begin,
                                    occurrence: occurrence
                                ),
                                to: .event(ChatEvent.sidebar.name, .end, occurrence: occurrence)
                            ),
                            container: "list",
                            containerAxes: .horizontal,
                            tolerance: 1
                        ).sampling(leadingGap: 0.25))
                    )
                }
            )
            AnimationSwiftTesting.expectPasses(Evaluator.evaluate(search, on: trace))
            let closed = try #require(trace.events.first {
                $0.name == ChatEvent.sidebar.name && $0.kind == .end
            })
            let lastVisible = try #require(trace.frames.last {
                $0.time < closed.time && $0.observation("divider")?.isVisible == true
            }?.observation("divider")?.frame)
            #expect(
                abs(lastVisible.maxX - trace.environment.windowSize.width) <= 1,
                "Carry the divider to the screen edge before hiding it"
            )
        }
        for result in report.results where !result.required {
            #expect(result.status == .pass, "\(result.id): \(result.summary)")
        }
    }

    @Test(arguments: [HingeAngle.closed, .halfOpen, .open])
    func testLandscapeHingePreservesConversation(_ angle: HingeAngle) async throws {
        let hinge = try #require(XCUIDevice.shared.hinge, "Use an iPhone Duo")
        let original = hinge.angle
        let app = UITestAppConfiguration.application()
        app.launch()
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        try #require(
            window.width > window.height && window.height >= 600,
            "Start with the inner display in landscape"
        )
        try tapChat(in: app)
        let alex = app.collectionViews.staticTexts["Alex Morgan"].firstMatch
        try #require(alex.waitForExistence(timeout: timeout))
        alex.tap()
        try await waitForLayout(.open, in: app, innerFrame: window)
        try assertConversation(in: app)
        try await AnimationHinge.withAngle(angle) {
            #expect(abs(hinge.angle - angle.radians) <= 0.001)
            try await waitForLayout(angle, in: app, innerFrame: window)
            try assertConversation(in: app)
            Attachment.record(
                app.screenshot().pngRepresentation,
                named: "conversation-at-hinge.png"
            )
        }
        #expect(abs(hinge.angle - original) <= 0.001)
        try await waitForLayout(.open, in: app, innerFrame: window)
        try assertConversation(in: app)
    }

    /// Angle readback can precede the display switch and the split's hinge layout.
    private func waitForLayout(
        _ angle: HingeAngle,
        in app: XCUIApplication,
        innerFrame: CGRect
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(timeout))
        var settled = 0
        var lastWindow = CGRect.zero
        var lastTitle = CGRect.zero
        repeat {
            lastWindow = app.windows.firstMatch.frame
            let title = app.navigationBars.buttons["Alex Morgan"].firstMatch
            var matches = false
            if title.exists {
                lastTitle = title.frame
                if angle == .closed {
                    matches = min(lastWindow.width, lastWindow.height) < 600
                        && !app.buttons["Expand Conversation"].exists
                } else {
                    let listRow = app.collectionViews.staticTexts["Jamie Chen"].firstMatch
                    let innerDisplay = abs(lastWindow.width - innerFrame.width) <= 1
                        && abs(lastWindow.height - innerFrame.height) <= 1
                    if angle == .halfOpen {
                        // UIKit reserves a band around the hinge; the panes stay on either side.
                        matches = innerDisplay && listRow.exists
                            && listRow.frame.maxX <= innerFrame.midX + 1
                            && lastTitle.minX >= innerFrame.midX
                            && app.textViews["Message"].frame.minX >= innerFrame.midX
                    } else {
                        matches = innerDisplay
                            && abs(lastTitle.minX - (innerFrame.minX + innerFrame.width * 0.42 + 20)) <= 1
                    }
                }
            }
            settled = matches ? settled + 1 : 0
            if settled == 3 { return }
            try await Task.sleep(for: .milliseconds(100))
        } while clock.now < deadline
        try #require(
            settled == 3,
            "Settle the conversation at hinge \(angle.radians): window \(lastWindow), title \(lastTitle)"
        )
    }

    private func tapChat(in app: XCUIApplication) throws {
        let tab = app.tabBars.buttons["Chat"]
        if tab.waitForExistence(timeout: 1) { tab.tap(); return }
        let vertical = app.buttons["Chat"]
        if vertical.exists { vertical.tap(); return }
        let chat = app.cells["Chat"]
        if !chat.exists {
            let toggle = app.buttons["Toggle sidebar"]
            try #require(toggle.waitForExistence(timeout: timeout))
            toggle.tap()
        }
        try #require(chat.waitForExistence(timeout: timeout))
        chat.tap()
    }

    private func assertConversation(in app: XCUIApplication) throws {
        let title = app.navigationBars.buttons["Alex Morgan"].firstMatch
        let composer = app.textViews["Message"]
        try #require(title.waitForExistence(timeout: timeout))
        try #require(composer.wait(for: \.isHittable, toEqual: true, timeout: timeout))
        let sent = NSPredicate(format: "label == %@ AND value == 'Sent'", "See you at two!")
        let latest = app.staticTexts.matching(sent).firstMatch
        try #require(latest.wait(for: \.isHittable, toEqual: true, timeout: timeout))
        #expect(
            latest.frame.maxY <= composer.frame.minY + 1,
            "Keep the newest message clear of the composer"
        )
    }
}
