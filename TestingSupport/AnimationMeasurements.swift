import AnimationTesting

/// Geometry observation must not become part of the measured callback workload.
enum AnimationMeasurements {
    static let nativeStartupDelay = 10.0
    static let nativeReadDelay = 20.0

    enum MeasurementError: Error { case missingCadence, incompatibleRuns }

    static func callbackSuite(from suite: CheckSuite) -> CheckSuite {
        CheckSuite(
            id: suite.id,
            checks: suite.checks.filter {
                if case .callbackGaps = $0.kind { return true }
                return false
            }
        )
    }

    static func evaluate(
        _ suite: CheckSuite,
        geometry: AnimationTrace,
        cadence: AnimationTrace?
    ) throws -> Report {
        var report = Evaluator.evaluate(suite, on: geometry)
        let callbacks = callbackSuite(from: suite)
        guard !callbacks.checks.isEmpty else { return report }
        guard let cadence else { throw MeasurementError.missingCadence }
        let a = geometry.environment
        let b = cadence.environment
        guard geometry.runKind == .functional,
              cadence.runKind == .performance,
              cadence.scenario.parameters["measurementMode"] == "cadence",
              cadence.sampling.geometrySource == "none",
              !cadence.frames.isEmpty,
              cadence.frames.allSatisfy({ $0.label == nil && $0.observations.isEmpty }),
              geometry.scenario.id == cadence.scenario.id,
              geometry.scenario.steps.map(\.action) == cadence.scenario.steps.map(\.action),
              geometry.scenario.parameters["defect"] == cadence.scenario.parameters["defect"],
              geometry.scenario.parameters["timeScale"] == cadence.scenario.parameters["timeScale"],
              a.appBundleID == b.appBundleID,
              a.appVersion == b.appVersion,
              a.appBuild == b.appBuild,
              a.buildConfiguration == b.buildConfiguration,
              a.osVersion == b.osVersion,
              a.deviceModel == b.deviceModel,
              a.isSimulator == b.isSimulator,
              a.windowSize == b.windowSize,
              a.displayScale == b.displayScale,
              a.appearance == b.appearance,
              a.contentSizeCategory == b.contentSizeCategory,
              a.slowAnimations.state == b.slowAnimations.state else {
            throw MeasurementError.incompatibleRuns
        }
        let measured = Evaluator.evaluate(callbacks, on: cadence).results
        let byID = Dictionary(uniqueKeysWithValues: measured.map { ($0.id, $0) })
        report.results = report.results.map { byID[$0.id] ?? $0 }
        return report
    }
}
