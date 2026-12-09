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
