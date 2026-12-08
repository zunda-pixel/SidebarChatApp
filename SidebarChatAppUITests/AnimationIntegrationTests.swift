import AnimationTesting
import AnimationTestingSwiftTesting
import AnimationTestingUIAutomation
import Foundation
import Testing
import XCUIAutomation

/// One serialized owner for the app and hinge, including all parameterized cases.
@Suite(.serialized, UITestDeviceTrait())
@MainActor
struct AnimationIntegrationTests {
    private let timeout: TimeInterval = 20

    private func application() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en-US)", "-AppleLocale", "en_US"]
        return app
    }

    @Test(arguments: ["open-conversation", "contact-title", "contact-title-expanded"])
    func testLandscapeRecordedAnimations(_ scenario: String) async throws {
        let app = application()
        app.launchEnvironment["ANIMATION_TESTING_SCENARIO"] = scenario
        app.launchEnvironment["ANIMATION_TESTING_UI_RESULTS"] = "1"
        app.launch()
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        try #require(window.width > window.height && window.height >= 600, "Use the inner display in landscape")
        let start = app.buttons["animation-testing-start"]
        try #require(start.waitForExistence(timeout: timeout))
        let budget = try #require((start.value as? String).flatMap(Double.init))
        try #require(budget.isFinite && budget > 0 && budget < 60)
        start.tap()
        // Do not let hierarchy queries perturb the main-thread geometry samples.
        try await Task.sleep(for: .seconds(budget))
        let result = app.staticTexts[AnimationTestingUIResult.identifier]
        try #require(result.waitForExistence(timeout: timeout), "Publish the production probe result")
        try #require(result.wait(for: \.label, toEqual: AnimationTestingUIResult.readyLabel, timeout: timeout))
        let payload = try #require(result.value as? String)
        switch try AnimationTestingUIResult.decode(payload) {
        case let .completed(trace, suite):
            #expect(trace.scenario.id == scenario)
            #expect(!trace.frames.isEmpty)
            #expect(!suite.checks.isEmpty)
            Attachment.record(try trace.encoded(), named: "\(scenario)-trace.json")
            Attachment.record(try JSONEncoder().encode(suite), named: "\(scenario)-suite.json")
            AnimationSwiftTesting.expectPasses(Evaluator.evaluate(suite, on: trace))
        case let .failed(message):
            Issue.record("Production scenario failed: \(message)", severity: .error)
        }
    }

    @Test(arguments: [HingeAngle.closed, .halfOpen, .open])
    func testLandscapeHingePreservesConversation(_ angle: HingeAngle) async throws {
        let hinge = try #require(XCUIDevice.shared.hinge, "Use an iPhone Duo")
        let original = hinge.angle
        let app = application()
        app.launch()
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        try #require(window.width > window.height && window.height >= 600, "Start with the inner display in landscape")
        try tapChat(in: app)
        let alex = app.collectionViews.staticTexts["Alex Morgan"].firstMatch
        try #require(alex.waitForExistence(timeout: timeout))
        alex.tap()
        try assertConversation(in: app)
        try await AnimationHinge.withAngle(angle) {
            #expect(abs(hinge.angle - angle.radians) <= 0.001)
            try assertConversation(in: app)
            Attachment.record(app.screenshot().pngRepresentation, named: "conversation-at-hinge.png")
        }
        #expect(abs(hinge.angle - original) <= 0.001)
        try assertConversation(in: app)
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
        #expect(latest.frame.maxY <= composer.frame.minY + 1, "Keep the newest message clear of the composer")
    }
}
