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

    @MainActor
    func steps(chat: ChatSplitViewController, window: UIWindow, probe: AnimationProbe, folder: URL) -> [ScenarioRunner.Step] {
        let open = ScenarioRunner.Step("select Alex Morgan", at: 0) { chat.toggleRowForTesting(0) }
        func driven(_ mode: PropertyAnimatorDriver.Mode) -> [ScenarioRunner.Step] {
            [.init("select Alex Morgan with a driven animator", at: 0) {
                let driver = PropertyAnimatorDriver(
                    name: "transition.open", mode: mode, instrumentation: AppInstrumentation.shared, probe: probe
                )
                AppInstrumentation.animators.claim("transition.open", by: driver)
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
            let setup: [ScenarioRunner.Step] = expanded
                ? [open, .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() }]
                : [open]
            let opening = expanded ? 2 : 1
            return setup + [
                .init("open contact", at: Double(opening) * Self.settled) { chat.toggleContactForTesting() },
                .init("close contact", at: Double(opening) * Self.settled + 2.0) { chat.toggleContactForTesting() },
            ]
        case .openConversation:
            return [open]
        case .openThenClose:
            return [open, .init("deselect Alex Morgan", at: Self.interruption) { chat.toggleRowForTesting(0) }]
        case .switchDuringOpen:
            return [open, .init("select Jamie Chen", at: Self.interruption) { chat.toggleRowForTesting(1) }]
        case .rotateDuringOpen:
            // `requestGeometryUpdate` does not rotate this simulator, so the host rotates it
            // with sim-use when this request file appears. See tests/animation/run.py.
            return [open, .init("request host rotation to portrait", at: Self.interruption) {
                try? Data("rotate portrait".utf8).write(to: folder.appending(path: "host-request"))
            }]
        case .closeThenReopen:
            return [
                open,
                .init("deselect Alex Morgan", at: Self.settled) { chat.toggleRowForTesting(0) },
                .init("select Alex Morgan again", at: 2 * Self.settled) { chat.toggleRowForTesting(0) },
            ]
        case .reselectDuringClose:
            return [
                open,
                .init("deselect Alex Morgan", at: Self.settled) { chat.toggleRowForTesting(0) },
                .init("select Jamie Chen", at: Self.settled + Self.interruption) { chat.toggleRowForTesting(1) },
            ]
        case .expandRestore:
            return [
                open,
                .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() },
                .init("restore", at: 2 * Self.settled) { chat.toggleDetailSizeForTesting() },
            ]
        case .expandRestoreInHistory:
            return [
                open,
                .init("scroll back to message 21", at: 1.0) { chat.scrollMessagesForTesting(toMessageAt: 21) },
                .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() },
                .init("restore", at: 2 * Self.settled) { chat.toggleDetailSizeForTesting() },
            ]
        case .expandRestoreAtOldest:
            return [
                open,
                .init("scroll to the oldest message", at: 1.0) { chat.scrollMessagesToOldestForTesting() },
                .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() },
                .init("restore", at: 2 * Self.settled) { chat.toggleDetailSizeForTesting() },
            ]
        case .expandReverse:
            return [
                open,
                .init("expand", at: Self.settled) { chat.toggleDetailSizeForTesting() },
                .init("restore", at: Self.settled + Self.interruption) { chat.toggleDetailSizeForTesting() },
            ]
        case .sendMessage:
            return [
                open,
                .init("type", at: Self.settled) { chat.typeForTesting("On my way") },
                .init("send", at: Self.settled + 0.2) { chat.sendForTesting() },
            ]
        case .typeDraft:
            return [open] + (0..<10).map { index in
                .init("type", at: 1.0 + Double(index) * 0.05) { chat.typeForTesting("a") }
            }
        }
    }

    var end: ScenarioRunner.EndCondition {
        switch self {
        case .openConversation: .quietAfter(event: "transition.open", kind: .end, quiet: 1.0, timeout: 5)
        case .openThenClose: .quietAfter(event: "transition.sidebar", kind: .end, quiet: 1.0, timeout: 5)
        case .switchDuringOpen: .after(1.6)
        case .rotateDuringOpen: .after(3.0)
        case .typeDraft: .after(2.5)
        case .closeThenReopen: .after(2 * Self.settled + 1.6)
        case .reselectDuringClose, .expandReverse, .sendMessage: .after(Self.settled + 1.8)
        case .contactTitle, .contactTitleExpanded:
            .after((self == .contactTitleExpanded ? 2 : 1) * Self.settled + 4.0)
        case .expandRestore, .expandRestoreAtOldest, .expandRestoreInHistory: .after(2 * Self.settled + 1.4)
        case .openScrub, .openScrubCurved, .openReverse:
            .quietAfter(event: "animator.completion", kind: .instant, quiet: 1.0, timeout: 6)
        }
    }
}
