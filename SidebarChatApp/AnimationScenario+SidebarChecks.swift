import AnimationTesting

extension AnimationScenario.Checks {
    static var closeThenReopen: [Check] {
        let closing = TimeWindow(
            from: .event(ChatEvent.sidebar.name, .begin),
            to: .event(ChatEvent.sidebar.name, .end)
        )
        let reopening = TimeWindow(
            from: .event(ChatEvent.sidebar.name, .begin, occurrence: 1),
            to: .event(ChatEvent.sidebar.name, .end, occurrence: 1)
        )
        let reopened = TimeWindow(
            from: .event(ChatEvent.sidebar.name, .end, occurrence: 1, offset: 0.05),
            to: .traceEnd
        )
        return [
            Check(
                "list-visible-until-close",
                .visibility(Visibility(
                    elements: "list",
                    window: TimeWindow(
                        from: open.start,
                        to: closing.start
                    ),
                    container: "window",
                    containerAxes: .horizontal,
                    tolerance: 1
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
            ),
            Check(
                "closed-state",
                .finalState(FinalState(
                    at: Self.step(2, offset: -0.05),
                    state: Self.closedState,
                    elements: [
                        ElementExpectation(id: "list", visible: true),
                        ElementExpectation(id: "divider", visible: false)
                    ],
                    stableFor: 0.5
                ))
            ),
            Check(
                "reopened-state",
                .finalState(FinalState(
                    at: .traceEnd,
                    state: Self.openedState("Alex Morgan"),
                    elements: [
                        ElementExpectation(id: "title.detail", visible: true),
                        ElementExpectation(id: "divider", visible: true)
                    ],
                    stableFor: 0.8
                ))
            ),
            Self.noVerticalJump(
                "messages-no-vertical-jump-closing",
                closing,
                leadingGap: AnimationThresholds.sidebarLeadingSampleDelay
            ),
            Self.noVerticalJump(
                "messages-no-vertical-jump-reopening",
                reopening,
                leadingGap: AnimationThresholds.sidebarLeadingSampleDelay
            ),
            Check(
                "list-title-visible-closing",
                .visibility(Visibility(
                    elements: "title.list",
                    window: closing
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Check(
                "list-title-visible-reopening",
                .visibility(Visibility(
                    elements: "title.list",
                    window: reopening
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Check(
                "title-visible-reopening",
                .visibility(Visibility(
                    elements: "title.detail",
                    window: reopening
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Check(
                "divider-visible-reopening",
                .visibility(Visibility(
                    elements: "divider",
                    window: reopening
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Check(
                "divider-follows-detail-reopening",
                .relativePosition(RelativePosition(
                    subject: "divider",
                    .maxX,
                    reference: "detail",
                    .minX,
                    expected: .value(0),
                    tolerance: 1,
                    window: reopening
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            // The grip leaves with the divider in the commit that ends the slide at the screen edge.
            Check(
                "grip-visible-closing",
                .visibility(Visibility(
                    elements: "grip.*",
                    window: TimeWindow(
                        from: closing.start,
                        to: .event(ChatEvent.sidebar.name, .end, offset: -0.05)
                    )
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Check(
                "grip-visible-reopening",
                .visibility(Visibility(
                    elements: "grip.*",
                    window: reopening
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Self.gripOnDivider("grip-follows-divider-closing", closing),
            Self.gripOnLine("grip-on-divider-line-closing", closing),
            Self.gripOnDivider("grip-follows-divider-reopening", reopening),
            Self.gripOnLine("grip-on-divider-line-reopening", reopening),
            Check(
                "bubbles-no-overlap",
                .noOverlap(NoOverlap(
                    elements: "message.*",
                    window: TimeWindow(
                        from: reopening.start,
                        to: .traceEnd
                    )
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Check(
                "sizing-no-repeats",
                .eventBudget(EventBudget(
                    name: ChatEvent.messageSize.selector,
                    window: .wholeTrace,
                    maximumDuplicates: 0,
                    minimumCount: 1
                ))
            ),
            Self.sizingBudget(84),
            Check(
                "no-work-after-reopen",
                .quiescence(Quiescence(
                    events: [ChatEvent.messageSize.selector, "list.row.*"],
                    window: reopened
                ))
            ),
            Check(
                "panes-still-after-reopen",
                .quiescence(Quiescence(
                    stillElements: "message.*",
                    tolerance: 0.5,
                    window: reopened
                ))
            ),
        ]
    }

    static var reselectDuringClose: [Check] {
        let last = TimeWindow(
            from: .event(ChatEvent.sidebar.name, .end, occurrence: -1, offset: 0.05),
            to: .traceEnd
        )
        // Deselecting and reselecting block the main thread back to back, so the reversal is
        // observed from the second sidebar change.
        let reversing = TimeWindow(
            from: .event(ChatEvent.sidebar.name, .begin, occurrence: 1),
            to: .traceEnd
        )
        return [
            Check(
                "reselected-state",
                .finalState(FinalState(
                    at: .traceEnd,
                    state: Self.openedState("Jamie Chen"),
                    elements: [
                        ElementExpectation(id: "title.detail", visible: true),
                        ElementExpectation(id: "divider", visible: true)
                    ],
                    stableFor: 0.8
                ))
            ),
            Check(
                "divider-visible-reversing",
                .visibility(Visibility(
                    elements: "divider",
                    window: reversing
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Check(
                "grip-visible-reversing",
                .visibility(Visibility(
                    elements: "grip.*",
                    window: reversing
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Self.gripOnDivider("grip-follows-divider-reversing", reversing),
            Self.gripOnLine("grip-on-divider-line-reversing", reversing),
            Self.noVerticalJump(
                "messages-no-vertical-jump",
                reversing,
                leadingGap: AnimationThresholds.sidebarLeadingSampleDelay
            ),
            Check(
                "list-title-visible",
                .visibility(Visibility(
                    elements: "title.list",
                    window: reversing
                ).sampling(leadingGap: AnimationThresholds.sidebarLeadingSampleDelay))
            ),
            Check(
                "bubbles-no-overlap",
                .noOverlap(NoOverlap(elements: "message.*", window: last))
            ),
            Check(
                "messages-inside-window",
                .visibility(Visibility(
                    elements: "message.*",
                    window: last,
                    container: "window",
                    containerAxes: .horizontal
                ))
            ),
            Self.sizingBudget(252),
            Check(
                "no-work-after-reselect",
                .quiescence(Quiescence(
                    events: [ChatEvent.messageSize.selector, "list.row.*"],
                    window: last
                ))
            ),
            Check(
                "panes-still-after-reselect",
                .quiescence(Quiescence(
                    stillElements: "message.*",
                    tolerance: 0.5,
                    window: last
                ))
            ),
        ]
    }

    private static let closedState = [
        ChatStateKey.listSelection.rawValue: "none",
        ChatStateKey.detailConversation.rawValue: "none",
        ChatStateKey.conversationSelected.rawValue: "false",
        ChatStateKey.pendingConversation.rawValue: "none",
        ChatStateKey.sidebar.rawValue: "visible",
        ChatStateKey.detailTitle.rawValue: "none",
        ChatStateKey.detailExpanded.rawValue: "false",
    ]
}
