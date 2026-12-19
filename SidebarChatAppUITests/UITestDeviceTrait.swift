import Testing

/// One simulator is a shared resource even when several Swift Testing suites run.
struct UITestDeviceTrait: TestTrait, SuiteTrait, TestScoping {
    typealias TestScopeProvider = Self
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
        testCase == nil ? nil : self
    }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        await UITestDeviceGate.shared.acquire()
        do {
            try Task.checkCancellation()
            try await UITestDeviceContext.$ownsDevice.withValue(true) {
                try await function()
            }
        } catch {
            await UITestDeviceGate.shared.release()
            throw error
        }
        await UITestDeviceGate.shared.release()
    }
}

enum UITestDeviceContext {
    @TaskLocal static var ownsDevice = false
}

private actor UITestDeviceGate {
    static let shared = UITestDeviceGate()
    private var owned = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if owned {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            owned = true
        }
    }

    func release() {
        if waiting.isEmpty {
            owned = false
        } else {
            waiting.removeFirst().resume()
        }
    }
}
