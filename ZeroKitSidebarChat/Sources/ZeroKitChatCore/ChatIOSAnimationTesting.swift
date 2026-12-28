#if os(iOS)
import Foundation
import UIKit
import ZeroKitIOS

@MainActor
final class ChatIOSAnimationTesting {
    let recorder: ChatAnimationRecorder
    let referenceLayout: Bool
    private weak var canvas: ZeroKitIOSCanvasView?
    private weak var controller: UIViewController?
    private var referenceSize = CGSize(width: 951, height: 669)
    private var scheduled = false

    init?(scene: ChatScene) {
        let env = ProcessInfo.processInfo.environment
        guard let scenario = env["ANIMATION_TESTING_SCENARIO"] else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AnimationTesting")
        try? FileManager.default.removeItem(at: folder)
        let scale = env["ANIMATION_TESTING_TIME_SCALE"].flatMap(Double.init) ?? 1
        let cadence = env["ANIMATION_TESTING_RUN"] == "cadence"
        guard let recorder = ChatAnimationRecorder(
            scenario: scenario,
            output: folder.appendingPathComponent("\(scenario).json"),
            cadence: cadence,
            timeScale: scale
        ) else {
            print("ANIMATION_TESTING_ERROR unknown scenario \(scenario)")
            return nil
        }
        self.recorder = recorder
        referenceLayout = env["ANIMATION_TESTING_REFERENCE_LAYOUT"] == "1"
        if referenceLayout { scene.isPad = false }
        scene.animationRecorder = recorder
    }

    func attach(canvas: ZeroKitIOSCanvasView, controller: UIViewController) {
        self.canvas = canvas
        self.controller = controller
        layout()
    }

    var safeArea: UIEdgeInsets {
        referenceSize.width > referenceSize.height
            ? UIEdgeInsets(top: 12, left: 0, bottom: 20, right: 84)
            : UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0)
    }

    func layout() {
        guard referenceLayout, let canvas, let root = controller?.view else { return }
        canvas.autoresizingMask = []
        canvas.transform = .identity
        canvas.bounds = CGRect(origin: .zero, size: referenceSize)
        canvas.center = CGPoint(x: root.bounds.midX, y: root.bounds.midY)
        let scale = min(1, root.bounds.width / referenceSize.width, root.bounds.height / referenceSize.height)
        if scale > 0 && scale < 1 {
            canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }

    func appeared(scene: ChatScene) {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self, weak scene] in
            guard let self, let scene, let canvas = self.canvas else { return }
            let recorder = self.recorder
            recorder.prepare(scene, size: canvas.bounds.size)
            let window = canvas.window
            let screen = window?.windowScene?.screen
            var env = ChatTraceEnvironment()
            let info = Bundle.main.infoDictionary ?? [:]
            env.appBundleID = Bundle.main.bundleIdentifier ?? env.appBundleID
            env.appVersion = info["CFBundleShortVersionString"] as? String ?? ""
            env.appBuild = info["CFBundleVersion"] as? String ?? ""
            #if DEBUG
            env.buildConfiguration = "Debug"
            #else
            env.buildConfiguration = "Release"
            #endif
            env.osName = UIDevice.current.systemName
            env.osVersion = UIDevice.current.systemVersion
            env.deviceModel = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
                ?? UIDevice.current.model
            #if targetEnvironment(simulator)
            env.isSimulator = true
            #endif
            env.screenSize = ChatTraceSize(screen?.bounds.size ?? canvas.bounds.size)
            env.windowSize = ChatTraceSize(canvas.bounds.size)
            env.displayScale = Double(canvas.traitCollection.displayScale)
            env.maximumFramesPerSecond = screen?.maximumFramesPerSecond ?? 60
            env.appearance = canvas.traitCollection.userInterfaceStyle == .dark ? "dark" : "light"
            env.contentSizeCategory = canvas.traitCollection.preferredContentSizeCategory.rawValue
            let layerSpeed = Double(window?.layer.speed ?? 1)
            let speed = layerSpeed < 1 ? layerSpeed : 1 / recorder.timeScale
            recorder.animationSpeedFromHost = layerSpeed < 1
            env.slowAnimations = ChatTraceSlow(
                state: speed < 1 ? "enabled" : "disabled",
                measuredSpeed: speed,
                method: layerSpeed < 1 ? "window layer speed" : "ZeroKit animation clock"
            )
            env.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            if self.referenceLayout {
                env.notes["layout"] = "iPhone Duo reference viewport hosted in the iOS app"
            }
            recorder.environment = env
            let folder = recorder.output.deletingLastPathComponent()
            recorder.rotate = { [weak self, weak canvas] in
                guard let self else { return }
                if self.referenceLayout {
                    self.referenceSize = CGSize(width: self.referenceSize.height, height: self.referenceSize.width)
                    self.layout()
                    canvas?.requestRender()
                } else {
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try? Data("rotate portrait".utf8).write(
                        to: folder.appendingPathComponent("host-request"), options: .atomic
                    )
                }
            }
            recorder.onFinish = { result in
                switch result {
                case .success(let url):
                    let runID = ProcessInfo.processInfo.environment["ANIMATION_TESTING_RUN_ID"] ?? "native"
                    let marker = folder.appendingPathComponent("\(recorder.scenario).ready")
                    do {
                        try Data(runID.utf8).write(to: marker, options: .atomic)
                        print("ANIMATION_TESTING_TRACE \(url.path)")
                    } catch {
                        print("ANIMATION_TESTING_ERROR \(error)")
                    }
                case .failure(let error):
                    print("ANIMATION_TESTING_ERROR \(error)")
                }
            }
            recorder.start()
            canvas.requestRender()
        }
    }
}
#endif
