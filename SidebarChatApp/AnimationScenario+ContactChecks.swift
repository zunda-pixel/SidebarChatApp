import AnimationTesting

extension AnimationScenario.Checks {
    static func contactTitle(expanded: Bool) -> [Check] {
        let opening = expanded ? 2 : 1
        let closing = opening + 1
        // Measure the real native-host handoff, independently of column-swap cost
        // and animation speed. The frame after reparenting is part of each window.
        let windows: [(String, TimeWindow)] = (0...1).map { occurrence in
            (
                occurrence == 0 ? "opening" : "closing",
                TimeWindow(
                    from: .event(
                        ChatEvent.contactHostRestore.name,
                        .begin,
                        occurrence: occurrence,
                        offset: -0.05
                    ),
                    to: .event(
                        ChatEvent.contactHostRestore.name,
                        .end,
                        occurrence: occurrence,
                        offset: 0.8
                    )
                )
            )
        }
        let states = [
            Check(
                "contact-opened",
                .finalState(FinalState(
                    at: Self.step(closing, offset: -0.05),
                    state: [
                        ChatStateKey.contactShown.rawValue: "true",
                        ChatStateKey.titleAlignmentActive.rawValue: "false",
                    ],
                    stableFor: 0.3
                ))
            ),
            Check(
                "contact-closed",
                .finalState(FinalState(
                    at: .traceEnd,
                    state: Self.openedState(
                        "Alex Morgan",
                        expanded: expanded
                    ).merging([
                        ChatStateKey.contactShown.rawValue: "false",
                        ChatStateKey.titleAlignmentActive.rawValue: "false"
                    ]) { $1 },
                    stableFor: 0.8
                ))
            ),
        ]
        // In split view the list and its divider leave as the contact opens and return as it
        // closes. The grip moves with the divider; UIKit detaches the list soon after the
        // opening slide starts, so that window covers its first 0.4 s.
        let gripWindows = expanded ? [] : [
            (
                "opening",
                TimeWindow(
                    from: Self.step(opening),
                    to: Self.step(opening, offset: 0.4)
                )
            ),
            (
                "closing",
                TimeWindow(
                    from: Self.step(closing),
                    to: .event(ChatEvent.contactHostRestore.name, .begin, occurrence: 1)
                )
            ),
        ]
        let grip = gripWindows.flatMap { phase, window in
            [
                Check(
                    "grip-visible-contact-\(phase)",
                    .visibility(Visibility(
                        elements: "grip.*",
                        window: window
                    ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
                ),
                Self.gripOnDivider("grip-follows-divider-contact-\(phase)", window),
                Self.gripOnLine("grip-on-divider-line-contact-\(phase)", window),
            ]
        }
        return states + grip + windows.flatMap { phase, window in
            [
                Check(
                    "latest-message-keeps-composer-gap-\(phase)",
                    .relativePosition(RelativePosition(
                        subject: "message.\(AnimationThresholds.sampleMessageCount - 1)",
                        .maxY,
                        reference: "composer",
                        .minY,
                        expected: .value(-16),
                        tolerance: 1,
                        window: window
                    ).sampling(
                        leadingGap: AnimationThresholds.leadingSampleDelay,
                        interiorGap: AnimationThresholds.resizeSampleGap
                    ))
                ),
                Check(
                    "title-leading-\(phase)",
                    .relativePosition(RelativePosition(
                        subject: "title.detail",
                        .minX,
                        reference: "detail",
                        .minX,
                        expected: .value(20),
                        tolerance: 0.15,
                        window: window
                    ))
                ),
                Check(
                    "title-top-\(phase)",
                    .relativePosition(RelativePosition(
                        subject: "title.detail",
                        .minY,
                        reference: "detail",
                        .minY,
                        expected: .value(24),
                        tolerance: 0.15,
                        window: window
                    ))
                ),
                Check(
                    "title-content-\(phase)",
                    .relativePosition(RelativePosition(
                        subject: "title.content",
                        .minX,
                        reference: "title.detail",
                        .minX,
                        expected: .value(6),
                        tolerance: 0.15,
                        window: window
                    ))
                ),
            ]
        }
    }
}
