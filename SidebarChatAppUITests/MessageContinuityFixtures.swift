import AnimationTesting
import Foundation
import Testing

enum MessageContinuityFixtures {
    static func verify() throws {
        let suite = CheckSuite(id: "lifetime-fixture", checks: [
            Check("no-vertical-jump-message.*", .continuity(Continuity(
                elements: "message.*", edge: .minY, maximumSpeed: 400, allowance: 1,
                window: .wholeTrace, minimumCoverage: 0.9, minimumFrames: 3
            )))
        ])
        let valid = trace()
        let raw = Evaluator.evaluate(suite, on: valid)
        #expect(raw.results[0].status == .inconclusive, "Reproduce coverage after a row legitimately leaves")
        let scoped = MessageContinuityScopes.resolve(suite, on: valid)
        let fixed = Evaluator.evaluate(scoped, on: valid)
        #expect(fixed.results.count == 2)
        #expect(fixed.results.allSatisfy { $0.status == .pass && $0.required })
        guard case .continuity(let limits) = suite.checks[0].kind else { return }
        for check in scoped.checks {
            guard case .continuity(var actual) = check.kind else { Issue.record("Keep continuity checks"); continue }
            actual.elements = limits.elements
            actual.window = limits.window
            #expect(actual == limits, "Keep every numeric limit and sampling requirement")
        }
        let jumping = trace(jump: true)
        let jumpSuite = MessageContinuityScopes.resolve(suite, on: jumping)
        #expect(jumpSuite == suite, "Never scope away a jump found by the original check")
        #expect(Evaluator.evaluate(jumpSuite, on: jumping).results[0].status == .fail)
        for damaged in [trace(dropSamples: true), trace(missingEnd: true), trace(missingBegin: true)] {
            let report = Evaluator.evaluate(MessageContinuityScopes.resolve(suite, on: damaged), on: damaged)
            #expect(report.results.contains { $0.status != .pass && $0.required }, "Lost tracking must remain unsuccessful")
        }
        Attachment.record(try JSONEncoder().encode(raw), named: "lifetime-before-report.json")
        Attachment.record(try JSONEncoder().encode(fixed), named: "lifetime-after-report.json")
    }

    static func verifySamplingClock() throws {
        let suite = CheckSuite(id: "delivery-fixture", checks: [
            Check("selection", .callbackGaps(CallbackGaps(
                window: TimeWindow(from: .event("scenario.step", .instant), to: .event("transition.open", .begin, offset: 0.1)),
                maximumInterval: 0.05
            )))
        ])
        var sample = trace()
        sample.scenario.parameters["sampleDeliveryClock"] = ProbeDeliveryClock.version
        let display = [0.35, 0.39, 0.5, 0.55, 0.566, 0.6]
        let delivery = [0.355, 0.535, 0.54, 0.553, 0.57, 0.605]
        sample.frames = display.enumerated().map { index, time in
            FrameRecord(index: index, time: time, targetTime: time + 1 / 60,
                        observations: [], label: index == 2 ? "manual" : nil)
        }
        sample.events = [EventRecord(time: 0.4, name: "scenario.step", kind: .instant),
                         EventRecord(time: 0.48, name: "transition.open", kind: .begin)]
        sample.events += delivery.enumerated().map { index, time in
            EventRecord(time: time, name: ProbeDeliveryClock.eventName, kind: .instant, input: ["index": String(index)])
        }
        let original = sample
        #expect(Evaluator.evaluate(suite, on: sample).results[0].status == .inconclusive)
        let report = try ProbeDeliveryClock.evaluate(suite, on: sample)
        #expect(report.results[0].status == .pass)
        #expect(report.results[0].framesInWindow == 3, "Do not count manual samples")
        #expect(sample == original, "Keep the original geometry and display clock")
        #expect(try ProbeDeliveryClock.timingTrace(from: sample).frames.count == sample.frames.count)
        var stalled = sample
        for (index, time) in [(3, 0.69), (4, 0.71), (5, 0.73)] {
            stalled.events[index + 2].time = time
        }
        #expect(try ProbeDeliveryClock.evaluate(suite, on: stalled).results[0].status == .fail,
                "Reject a real 155 ms stall with the original 50 ms threshold")
        var missing = sample
        missing.events.removeLast()
        #expect(throws: ProbeDeliveryClock.MappingError.self) { try ProbeDeliveryClock.timingTrace(from: missing) }
        var reordered = sample
        reordered.events[2].input["index"] = "5"
        #expect(throws: ProbeDeliveryClock.MappingError.self) { try ProbeDeliveryClock.timingTrace(from: reordered) }
        Attachment.record(try original.encoded(), named: "delivery-original-trace.json")
        Attachment.record(try ProbeDeliveryClock.timingTrace(from: original).encoded(), named: "delivery-timing-trace.json")
    }

    private static func trace(jump: Bool = false, dropSamples: Bool = false, missingEnd: Bool = false, missingBegin: Bool = false) -> AnimationTrace {
        var events = [EventRecord(time: 0, name: "message.display", kind: .instant,
                                  input: ["element": "message.0", "cell": "stable", "phase": "begin"])]
        if !missingBegin {
            events.append(EventRecord(time: 0.4, name: "message.display", kind: .instant,
                                      input: ["element": "message.11", "cell": "transient", "phase": "begin"]))
        }
        if !missingEnd {
            events.append(EventRecord(time: 1.2, name: "message.display", kind: .instant,
                                      input: ["element": "message.11", "cell": "transient", "phase": "end"]))
        }
        let frames = (0...120).map { index -> FrameRecord in
            let time = Double(index) / 60
            var observations = [ElementObservation(id: "message.0", status: .observed,
                                                   frame: Rect(x: 20, y: 112, width: 200, height: 38))]
            if (24...72).contains(index) && !(dropSamples && (42...57).contains(index)) {
                observations.append(ElementObservation(id: "message.11", status: .observed,
                    frame: Rect(x: 20, y: 640 - Double(index - 24) * 0.4 + (jump && index >= 48 ? 44 : 0), width: 200, height: 38)))
            }
            return FrameRecord(index: index, time: time, targetTime: time + 1 / 60, observations: observations)
        }
        return AnimationTrace(
            scenario: ScenarioRecord(id: "lifetime-fixture", driver: "fixture"),
            environment: EnvironmentRecord(
                appBundleID: "fixture", appVersion: "1", appBuild: "1", buildConfiguration: "Debug",
                osName: "iOS", osVersion: "27.3", deviceModel: "fixture", isSimulator: true,
                screenSize: Size(width: 951, height: 669), windowSize: Size(width: 951, height: 669),
                displayScale: 3, maximumFramesPerSecond: 60, appearance: "light", contentSizeCategory: "L",
                slowAnimations: .init(state: .disabled, measuredSpeed: 1, method: "fixture"),
                thermalState: "nominal", lowPowerMode: false, batteryState: "unknown"
            ), origin: 0, runKind: .functional,
            sampling: SamplingRecord(phase: "fixture", frameSource: "fixture", geometrySource: "fixture",
                                     coordinateSpace: "window", trackedElements: ["message.*"]),
            frames: frames, events: events, completion: Completion(status: .finished), finishTime: 2
        )
    }
}
