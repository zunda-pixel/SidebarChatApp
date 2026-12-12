import AnimationTesting

extension AnimationScenario {
    var suite: CheckSuite {
        let checks: [Check] = switch self {
        case .openConversation: Checks.openConversation
        case .openThenClose: Checks.openThenClose
        case .switchDuringOpen: Checks.switchDuringOpen
        case .rotateDuringOpen: Checks.rotateDuringOpen
        case .openScrub, .openScrubCurved: Checks.openScrub
        case .openReverse: Checks.openReverse
        case .closeThenReopen: Checks.closeThenReopen
        case .reselectDuringClose: Checks.reselectDuringClose
        case .expandRestore: Checks.expandRestore
        case .expandRestoreInHistory: Checks.expandRestoreInHistory
        case .expandRestoreAtOldest: Checks.expandRestoreAtOldest
        case .expandReverse: Checks.expandReverse
        case .sendMessage: Checks.sendMessage
        case .typeDraft: Checks.typeDraft
        case .contactTitle, .contactTitleExpanded:
            Checks.contactTitle(expanded: self == .contactTitleExpanded)
        }
        return CheckSuite(id: rawValue, checks: checks)
    }

    /// Events-only runs for performance. Judged only on a physical device at normal speed;
    /// simulator traces report these checks as unsupported.
    var performanceSuite: CheckSuite {
        CheckSuite(id: rawValue + "-performance", checks: Checks.performance)
    }

    enum Checks {}
}

extension AnimationScenario.Checks {
    static let open = TimeWindow(
        from: .event(ChatEvent.open.name, .begin),
        to: .event(ChatEvent.open.name, .end)
    )

    static func step(_ index: Int, offset: Double = 0) -> TimeAnchor {
        .event("scenario.step", .instant, occurrence: index, offset: offset)
    }

    static func openedState(
        _ title: String,
        expanded: Bool = false
    ) -> [String: String] {
        [
            ChatStateKey.listSelection.rawValue: title,
            ChatStateKey.detailConversation.rawValue: title,
            ChatStateKey.detailTitle.rawValue: title,
            ChatStateKey.conversationSelected.rawValue: "true",
            ChatStateKey.pendingConversation.rawValue: "none",
            ChatStateKey.sidebar.rawValue: "hidden",
            ChatStateKey.detailExpanded.rawValue: "\(expanded)",
        ]
    }

    static func noVerticalJump(
        _ id: String,
        _ window: TimeWindow,
        elements: String = "message.*",
        required: Bool = true,
        speed: Double = AnimationThresholds.messageVerticalSpeed,
        allowance: Double = AnimationThresholds.messageVerticalAllowance,
        leadingGap: Double = AnimationThresholds.leadingSampleDelay,
        interiorGap: Double? = nil
    ) -> Check {
        Check(
            id,
            required: required,
            .continuity(Continuity(
                elements: ElementSelector(elements),
                edge: .minY,
                maximumSpeed: speed,
                allowance: allowance,
                window: window
            ).sampling(leadingGap: leadingGap, interiorGap: interiorGap))
        )
    }

    /// The capsules drawn by both halves of the divider grip coincide while the panes move.
    static func gripOnDivider(_ id: String, _ window: TimeWindow) -> Check {
        Check(
            id,
            .relativePosition(RelativePosition(
                subject: "grip.list",
                .midX,
                reference: "grip.detail",
                .midX,
                expected: .value(0),
                tolerance: 1,
                window: window
            ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
        )
    }

    /// The divider grip stays centered on the divider line while the panes move.
    static func gripOnLine(_ id: String, _ window: TimeWindow) -> Check {
        Check(
            id,
            .relativePosition(RelativePosition(
                subject: "grip.list",
                .midX,
                reference: "divider",
                .midX,
                expected: .value(0),
                tolerance: 1,
                window: window
            ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
        )
    }

    /// Message measurements are deterministic for a scenario, so more of them means an added layout pass.
    static func sizingBudget(_ count: Int) -> Check {
        Check(
            "sizing-within-baseline",
            .eventBudget(EventBudget(
                name: ChatEvent.messageSize.selector,
                window: .wholeTrace,
                maximumCount: count,
                minimumCount: 1
            ))
        )
    }
}
