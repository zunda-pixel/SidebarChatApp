import AnimationTesting
import UIKit

enum AnimationScenario: String, CaseIterable {
    case openConversation = "open-conversation"
    case openThenClose = "open-then-close"
    case switchDuringOpen = "switch-during-open"
    case rotateDuringOpen = "rotate-during-open"
    case typeDraft = "type-draft"
    case openScrub = "open-scrub"
    case openScrubCurved = "open-scrub-curved"
    case openReverse = "open-reverse"
    case closeThenReopen = "close-then-reopen"
    case reselectDuringClose = "reselect-during-close"
    case expandRestore = "expand-restore"
    case expandReverse = "expand-reverse"
    case expandRestoreAtOldest = "expand-restore-at-oldest"
    case expandRestoreInHistory = "expand-restore-in-history"
    case sendMessage = "send-message"
    case contactTitle = "contact-title"
    case contactTitleExpanded = "contact-title-expanded"

    /// Later steps start once the open has settled.
    static let settled: TimeInterval = 1.5

    /// The interruption arrives 120 ms into the 300 ms open animation.
    static let interruption: TimeInterval = 0.12

    /// Optional measured delay from the host request to the simulator's orientation change.
    private static let rotationLatency =
        ProcessInfo.processInfo.environment["ANIMATION_TESTING_ROTATION_LATENCY"]
            .flatMap(TimeInterval.init) ?? 0

    @MainActor
    func steps(
        chat: ChatSplitViewController,
        probe: AnimationProbe,
        folder: URL
    ) -> [ScenarioRunner.Step] {
        let open = ScenarioRunner.Step("select Alex Morgan", at: 0) { chat.toggleRowForTesting(0) }
        let expand = ScenarioRunner.Step(
            "expand",
            at: Self.settled
        ) { chat.toggleDetailExpansion() }
        let restore = ScenarioRunner.Step(
            "restore",
            at: 2 * Self.settled
        ) { chat.toggleDetailExpansion() }
        func driven(_ mode: PropertyAnimatorDriver.Mode) -> [ScenarioRunner.Step] {
            [.init("select Alex Morgan with a driven animator", at: 0) {
                let driver = PropertyAnimatorDriver(
                    name: ChatEvent.open.name,
                    mode: mode,
                    instrumentation: AppInstrumentation.shared,
                    probe: probe
                )
                AppInstrumentation.animators.claim(ChatEvent.open.name, by: driver)
                chat.toggleRowForTesting(0)
            }]
        }
        let fractions: [CGFloat] = [0, 0.25, 0.5, 0.75, 1]
        switch self {
        case .openScrub:
            return driven(.scrub(fractions: fractions, hold: 0.3, scrubsLinearly: true))
        case .openScrubCurved:
            return driven(.scrub(fractions: fractions, hold: 0.3, scrubsLinearly: false))
        case .openReverse:
            return driven(.reverse(after: 0.12, resumeAfter: 0.08))
        case .contactTitle, .contactTitleExpanded:
            let expanded = self == .contactTitleExpanded
            let setup = expanded ? [open, expand] : [open]
            let opening = expanded ? 2 * Self.settled : Self.settled
            return setup + [
                .init("open contact", at: opening) { chat.toggleContactForTesting() },
                .init("close contact", at: opening + 2.0) { chat.toggleContactForTesting() },
            ]
        case .openConversation:
            return [open]
        case .openThenClose:
            return [
                open,
                .init("deselect Alex Morgan", at: Self.interruption) { chat.toggleRowForTesting(0) }
            ]
        case .switchDuringOpen:
            return [
                open,
                .init("select Jamie Chen", at: Self.interruption) { chat.toggleRowForTesting(1) }
            ]
        case .rotateDuringOpen:
            // `requestGeometryUpdate` does not rotate this simulator, so the host rotates it
            // with sim-use when this request file appears. See tests/animation/run.py.
            let delay = Self.interruption - Self.rotationLatency
            let rotate = ScenarioRunner.Step(
                "request host rotation to portrait",
                at: max(0, delay)
            ) {
                try? Data("rotate portrait".utf8)
                    .write(to: folder.appending(path: "host-request"), options: .atomic)
            }
            // On a slow host the rotate command can take longer than the entire slide.
            // Start the command first. The trace must still prove that the rotation overlapped.
            if delay < 0 {
                return [rotate, .init(open.action, at: -delay, perform: open.perform)]
            }
            return [open, rotate]
        case .closeThenReopen:
            return [
                open,
                .init("deselect Alex Morgan", at: Self.settled) { chat.toggleRowForTesting(0) },
                .init(
                    "select Alex Morgan again",
                    at: 2 * Self.settled
                ) { chat.toggleRowForTesting(0) },
            ]
        case .reselectDuringClose:
            return [
                open,
                .init("deselect Alex Morgan", at: Self.settled) { chat.toggleRowForTesting(0) },
                .init(
                    "select Jamie Chen",
                    at: Self.settled + Self.interruption
                ) { chat.toggleRowForTesting(1) },
            ]
        case .expandRestore:
            return [open, expand, restore]
        case .expandRestoreInHistory:
            let scroll = ScenarioRunner.Step("scroll back to message 21", at: 1.0) {
                chat.messages.scrollForTesting(toMessageAt: 21)
            }
            return [open, scroll, expand, restore]
        case .expandRestoreAtOldest:
            let scroll = ScenarioRunner.Step("scroll to the oldest message", at: 1.0) {
                chat.messages.scrollToOldestForTesting()
            }
            return [open, scroll, expand, restore]
        case .expandReverse:
            return [
                open,
                expand,
                .init(
                    "restore",
                    at: Self.settled + Self.interruption
                ) { chat.toggleDetailExpansion() }
            ]
        case .sendMessage:
            return [
                open,
                .init(
                    "type",
                    at: Self.settled
                ) { chat.messages.composer.insertTextForTesting("On my way") },
                .init("send", at: Self.settled + 0.2) { chat.messages.composer.sendForTesting() },
            ]
        case .typeDraft:
            return [open] + (0..<10).map { index in
                .init(
                    "type",
                    at: 1.0 + Double(index) * 0.05
                ) { chat.messages.composer.insertTextForTesting("a") }
            }
        }
    }

    var end: ScenarioRunner.EndCondition {
        switch self {
        case .openConversation: .quietAfter(
                event: ChatEvent.open.name,
                kind: .end,
                quiet: 1.0,
                timeout: 5
            )
        case .openThenClose: .quietAfter(
                event: ChatEvent.sidebar.name,
                kind: .end,
                quiet: 1.0,
                timeout: 5
            )
        case .switchDuringOpen: .after(1.6)
        case .rotateDuringOpen: .after(3.0 + max(0, Self.rotationLatency - Self.interruption))
        case .typeDraft: .after(2.5)
        case .closeThenReopen: .after(2 * Self.settled + 1.6)
        case .reselectDuringClose, .expandReverse, .sendMessage: .after(Self.settled + 1.8)
        case .contactTitle, .contactTitleExpanded:
            .after((self == .contactTitleExpanded ? 2 : 1) * Self.settled + 4.0)
        case .expandRestore, .expandRestoreAtOldest, .expandRestoreInHistory:
            .after(2 * Self.settled + 1.4)
        case .openScrub, .openScrubCurved, .openReverse:
            .quietAfter(event: "animator.completion", kind: .instant, quiet: 1.0, timeout: 6)
        }
    }
}
