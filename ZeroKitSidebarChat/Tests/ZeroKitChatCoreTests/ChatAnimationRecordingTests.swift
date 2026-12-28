#if os(macOS)
import AppKit
import XCTest
import ZeroKitCore
import ZeroKitMac
import ZeroKitTestKit
@testable import ZeroKitChatCore

/// Records the production scene at the iPhone Duo inner-display size for Animation Testing.
@MainActor
final class ChatAnimationRecordingTests: XCTestCase {
    func testRecordAnimationScenarios() throws {
        let env = ProcessInfo.processInfo.environment
        guard let directory = env["ZEROKIT_ANIMATION_OUTPUT"] else {
            throw XCTSkip("Set ZEROKIT_ANIMATION_OUTPUT or run ZeroKitSidebarChat/animation/run.py")
        }
        let requested = env["ZEROKIT_ANIMATION_SCENARIOS"]?.split(separator: ",").map(String.init)
            ?? ChatAnimationRecorder.scenarios
        let timeScale = env["ZEROKIT_ANIMATION_TIME_SCALE"].flatMap(Double.init) ?? 1
        for scenario in requested {
            try autoreleasepool {
                try MainActor.assumeIsolated {
                    try record(scenario, directory: URL(fileURLWithPath: directory),
                               cadence: false, timeScale: timeScale)
                    if scenario == "open-conversation" {
                        try record(scenario, directory: URL(fileURLWithPath: directory),
                                   cadence: true, timeScale: timeScale)
                    }
                }
            }
        }
    }

    private func record(_ scenario: String, directory: URL, cadence: Bool, timeScale: Double) throws {
        let folder = directory.appendingPathComponent(scenario)
            .appendingPathComponent(cadence ? "cadence" : "geometry")
        let output = folder.appendingPathComponent("trace.json")
        let recorder = try XCTUnwrap(ChatAnimationRecorder(scenario: scenario, output: output,
                                                           cadence: cadence, timeScale: timeScale))
        let scene = ChatScene()
        let landscape = CGSize(width: 951, height: 669)
        recorder.prepare(scene, size: landscape)

        var time = 0.0
        var portrait = false
        let harness = try ZeroKitTestHarness(viewportPt: landscape, scale: 1, isLightMode: true) { ctx, size, _, _, _ in
            let safe = portrait
                ? ZeroKitEdgeInsets(top: 24, leading: 0, bottom: 20, trailing: 0)
                : ZeroKitEdgeInsets(top: 12, leading: 0, bottom: 20, trailing: 84)
            scene.buildScene(ctx: ctx, input: ZeroKitFrameInput(
                viewportPt: size, safeArea: safe, scale: 1, isLightMode: true
            ))
        }
        try harness.renderFrame()

        recorder.clock = { time }
        recorder.environment.osName = "macOS"
        recorder.environment.osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        recorder.environment.deviceModel = "Headless iPhone Duo layout"
        recorder.environment.screenSize = ChatTraceSize(landscape)
        recorder.environment.windowSize = ChatTraceSize(landscape)
        recorder.environment.displayScale = 1
        recorder.environment.notes = [
            "clock": "Fixed 60 Hz simulation clock; not a measurement of device performance"
        ]
        if timeScale != 1 {
            recorder.environment.slowAnimations = ChatTraceSlow(
                state: "enabled", measuredSpeed: 1 / timeScale, method: "ZeroKit animation clock"
            )
        }
        var pendingRotation = false
        recorder.rotate = { pendingRotation = true }
        var failure: Error?
        recorder.onFinish = { result in
            if case .failure(let error) = result { failure = error }
        }
        recorder.start()
        try harness.renderFrame()

        let saveFrames = ProcessInfo.processInfo.environment["ZEROKIT_ANIMATION_FRAMES"] == "1" && !cadence
        var index = 0
        let limit = Int(20 * 60 * timeScale)
        while !recorder.finished && index < limit {
            index += 1
            time = Double(index) / 60.0
            if pendingRotation {
                pendingRotation = false
                portrait = true
                _ = try harness.resize(to: CGSize(width: landscape.height, height: landscape.width), render: false)
            }
            let size = harness.canvasView.bounds.size
            _ = scene.step(dt: 1.0 / 60.0, viewportPt: size, now: time)
            let frame = try harness.renderFrame()
            if saveFrames {
                let frames = folder.appendingPathComponent("frames")
                try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
                let rep = NSBitmapImageRep(cgImage: frame.image)
                try rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])?
                    .write(to: frames.appendingPathComponent(String(format: "%04d.jpg", index)))
            }
        }
        if let failure { throw failure }
        XCTAssertTrue(recorder.finished, "\(scenario) did not finish recording")
    }
}
#endif
