#if ANIMATION_TESTING_DEFECTS
import AnimationTesting
import Foundation
import Testing

extension AnimationIntegrationTests {
    @Test func rejectsInjectedMainThreadStall() async throws {
        let (trace, suite) = try await captureRecordedAnimation(
            "open-conversation",
            defect: "main-thread-delay"
        )
        let (cadence, cadenceSuite) = try await captureRecordedAnimation(
            "open-conversation",
            cadence: true,
            defect: "main-thread-delay"
        )
        #expect(trace.environment.buildConfiguration.contains("experimental-defects"))
        #expect(cadenceSuite == AnimationMeasurements.callbackSuite(from: suite))
        let report = try AnimationMeasurements.evaluate(suite, geometry: trace, cadence: cadence)
        let delay = try #require(report.results.first { $0.id == "main-thread-during-open" })
        #expect(delay.status == .fail)
        Attachment.record(try JSONEncoder().encode(report), named: "delay-control-report.json")
    }
}
#endif
