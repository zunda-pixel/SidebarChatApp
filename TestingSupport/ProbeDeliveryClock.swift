import AnimationTesting

/// Keeps geometry on its original clock and judges callback gaps at sample delivery.
enum ProbeDeliveryClock {
    static let version = "after-commit-v1"
    static let eventName = "sample.delivery"

    enum MappingError: Error {
        case incompleteSamples(expected: Int, actual: Int)
        case mismatchedIndex(Int)
    }

    static func timingTrace(from trace: AnimationTrace) throws -> AnimationTrace {
        let deliveries = trace.events.filter { $0.name == eventName && $0.kind == .instant }
        guard deliveries.count == trace.frames.count else {
            throw MappingError.incompleteSamples(expected: trace.frames.count, actual: deliveries.count)
        }
        var timing = trace
        timing.frames = try zip(trace.frames, deliveries).map { frame, delivery in
            guard delivery.input["index"] == String(frame.index) else { throw MappingError.mismatchedIndex(frame.index) }
            var sample = frame
            sample.time = delivery.time
            sample.observations = []
            return sample
        }
        let cadence = timing.frames.filter { $0.label == nil }
        timing.gaps = zip(cadence, cadence.dropFirst()).map { previous, next in
            ObservationGap(start: previous.time, end: next.time, reason: "Recorded main-run-loop sampling interval")
        }
        timing.sampling = SamplingRecord(
            phase: "sample-delivery", frameSource: "Actual delivery of each original probe sample",
            geometrySource: "none; retained in original trace", coordinateSpace: "none", trackedElements: []
        )
        return timing
    }

    static func callbackSuite(from suite: CheckSuite) -> CheckSuite {
        CheckSuite(id: suite.id, checks: suite.checks.filter {
            if case .callbackGaps = $0.kind { return true }
            return false
        })
    }

    static func evaluate(_ suite: CheckSuite, on trace: AnimationTrace) throws -> Report {
        var report = Evaluator.evaluate(suite, on: trace)
        let callbacks = callbackSuite(from: suite)
        guard trace.scenario.parameters["sampleDeliveryClock"] == version, !callbacks.checks.isEmpty else { return report }
        let timing = try timingTrace(from: trace)
        let results = Evaluator.evaluate(callbacks, on: timing).results
        let byID = Dictionary(uniqueKeysWithValues: results.map { ($0.id, $0) })
        report.results = report.results.map { byID[$0.id] ?? $0 }
        return report
    }
}
