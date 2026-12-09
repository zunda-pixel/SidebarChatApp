#if ANIMATION_TESTING_DEFECTS
import AnimationTesting
import AnimationTestingUIAutomation
import Foundation
import Testing
import XCUIAutomation

extension AnimationIntegrationTests {
    /// System-log suppression must not hide a real stall from the original callback check.
    @Test func rejectsInjectedMainThreadStall() async throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en-US)", "-AppleLocale", "en_US"]
        app.launchEnvironment["ANIMATION_TESTING_SCENARIO"] = "open-conversation"
        app.launchEnvironment["ANIMATION_TESTING_UI_RESULTS"] = "1"
        app.launchEnvironment["ANIMATION_TESTING_DEFECT"] = "main-thread-delay"
        app.launchEnvironment["OS_ACTIVITY_MODE"] = Self.measurementLoggingMode
        app.launch()
        defer { app.terminate() }
        let start = app.buttons["animation-testing-start"]
        try #require(start.waitForExistence(timeout: 20))
        let budget = try #require((start.value as? String).flatMap(Double.init))
        start.tap()
        try await Task.sleep(for: .seconds(budget))
        let result = app.staticTexts[AnimationTestingUIResult.identifier]
        try #require(result.waitForExistence(timeout: 20))
        try #require(result.wait(for: \.label, toEqual: AnimationTestingUIResult.readyLabel, timeout: 20))
        let payload = try #require(result.value as? String)
        switch try AnimationTestingUIResult.decode(payload) {
        case let .completed(trace, suite):
            #expect(trace.environment.buildConfiguration.contains("experimental-defects"))
            #expect(trace.scenario.parameters["runtimeDiagnostics"] == "none")
            #expect(trace.scenario.parameters["defect"] == "main-thread-delay")
            let report = try ProbeDeliveryClock.evaluate(suite, on: trace)
            let delay = try #require(report.results.first { $0.id == "main-thread-during-open" })
            #expect(delay.status == .fail)
            Attachment.record(try trace.encoded(), named: "delay-control-trace.json")
            Attachment.record(try JSONEncoder().encode(suite), named: "delay-control-suite.json")
            Attachment.record(try JSONEncoder().encode(report), named: "delay-control-report.json")
        case let .failed(message): Issue.record("Production scenario failed: \(message)", severity: .error)
        }
    }
}
#endif
