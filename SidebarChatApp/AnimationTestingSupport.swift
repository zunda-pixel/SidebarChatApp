import AnimationTesting
import MachO
import UIKit

enum AppInstrumentation {
    @MainActor static let shared = AnimationInstrumentation(
        subsystem: "com.example.SidebarChatApp",
        category: "AnimationTesting"
    )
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
        guard ProcessInfo.processInfo.environment["ANIMATION_TESTING_UI_RESULTS"] == "1" else {
            return nil
        }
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
        ProcessInfo.processInfo.environment["ANIMATION_TESTING_TIME_SCALE"]
            .flatMap(Double.init) ?? 1

    static func startIfRequested(in window: UIWindow) {
        let environment = ProcessInfo.processInfo.environment
        guard let id = environment["ANIMATION_TESTING_SCENARIO"],
              let scenario = AnimationScenario(rawValue: id) else { return }
        let performance = environment["ANIMATION_TESTING_RUN"] == "performance"
        let cadenceOnly = environment["ANIMATION_TESTING_RUN"] == "cadence"
        let folder = FileManager.default.temporaryDirectory.appending(path: "AnimationTesting")
        try? FileManager.default.removeItem(at: folder)
        guard let tabs = window.rootViewController as? UITabBarController else { return }
        tabs.selectedTab = tabs.tabs.first { $0.identifier == AppTab.chat.rawValue }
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
                guard let chatTab = tabs.selectedViewController as? ChatTabViewController else {
                    return
                }
                run(
                    scenario,
                    chatTab: chatTab,
                    window: window,
                    folder: folder,
                    performance: performance,
                    cadenceOnly: cadenceOnly
                )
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
            button.addAction(
                UIAction { [weak button] _ in
                    button?.removeFromSuperview()
                    start()
                },
                for: .touchUpInside
            )
            window.addSubview(button)
            return
        }
        #endif
        start()
    }

    private static func run(
        _ scenario: AnimationScenario,
        chatTab: ChatTabViewController,
        window: UIWindow,
        folder: URL,
        performance: Bool,
        cadenceOnly: Bool
    ) {
        let diagnostics = (0..<_dyld_image_count()).compactMap { index -> String? in
            guard let name = _dyld_get_image_name(index) else { return nil }
            let library = String(cString: name).split(separator: "/").last.map(String.init)
            return library == "libMainThreadChecker.dylib" || library == "libRPAC.dylib"
                ? library
                : nil
        }.sorted()
        var parameters = [
            "defect": "none",
            "runtimeDiagnostics": diagnostics.isEmpty ? "none" : diagnostics.joined(separator: ",")
        ]
        parameters["measurementMode"] = performance
            ? "performance"
            : cadenceOnly ? "cadence" : "geometry"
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
        let suite = performance
            ? scenario.performanceSuite
            : cadenceOnly
                ? AnimationMeasurements.callbackSuite(from: scenario.suite)
                : scenario.suite
        let probe = AnimationProbe(
            scenario: ScenarioRecord(
                id: scenario.rawValue,
                driver: "in-process",
                parameters: parameters
            ),
            configuration: .init(
                samplesGeometry: !performance && !cadenceOnly,
                buildConfiguration: configuration
            )
        )
        let chat = chatTab.splitChat
        chat.installAnimationTestingProbes(probe)
        probe.trackState {
            var state = chat.animationTestingState
            let stack = chatTab.stackNavigationState
            state[ChatStateKey.placement.rawValue] = stack.isActive ? "tabBar" : "sidebar"
            state[ChatStateKey.compactDetail.rawValue] = stack.title ?? "none"
            state[ChatStateKey.orientation.rawValue] = window.bounds.width > window.bounds.height
                ? "landscape"
                : "portrait"
            return state
        }
        let steps = scenario.steps(chat: chat, probe: probe, folder: folder).map {
            ScenarioRunner.Step($0.action, at: $0.at * timeScale, perform: $0.perform)
        }
        let end: ScenarioRunner.EndCondition = switch scenario.end {
        case let .after(time): .after(time * timeScale)
        case let .quietAfter(event, kind, quiet, timeout):
            .quietAfter(event: event, kind: kind, quiet: quiet, timeout: timeout * timeScale)
        }
        let runner = ScenarioRunner(
            probe: probe,
            instrumentation: AppInstrumentation.shared,
            steps: steps,
            end: end,
            output: folder.appending(path: "\(scenario.rawValue).json")
        )
        self.runner = runner
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try encoder.encode(suite)
                .write(to: folder.appending(path: "\(scenario.rawValue).suite.json"))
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
                    try JSONEncoder().encode(resolved).write(
                        to: folder.appending(path: "\(scenario.rawValue).suite.json"),
                        options: .atomic
                    )
                    let runID = ProcessInfo.processInfo.environment["ANIMATION_TESTING_RUN_ID"] ?? "native"
                    try Data(runID.utf8).write(
                        to: folder.appending(path: "\(scenario.rawValue).ready"),
                        options: .atomic
                    )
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
