import AnimationTesting

extension AnimationScenario.Checks {
    private static let settled = TimeWindow(
        from: .event(ChatEvent.open.name, .end, offset: 0.05),
        to: .traceEnd
    )

    static var openConversation: [Check] {
        [
            Check(
                "title-follows-pane",
                required: false,
                .relativePosition(RelativePosition(
                    subject: "title.detail",
                    .minX,
                    reference: "divider",
                    .midX,
                    expected: .value(AnimationThresholds.titleOffset),
                    tolerance: AnimationThresholds.titleStrictTolerance,
                    window: open
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
            ),
            Check(
                "title-within-baseline-envelope",
                .relativePosition(RelativePosition(
                    subject: "title.detail",
                    .minX,
                    reference: "divider",
                    .midX,
                    expected: .value(AnimationThresholds.titleEnvelopeCenter),
                    tolerance: AnimationThresholds.titleEnvelopeHalfWidth,
                    window: open
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
            ),
            Check(
                "messages-no-vertical-jump",
                .continuity(Continuity(
                    elements: "message.*",
                    edge: .minY,
                    maximumSpeed: AnimationThresholds.messageVerticalSpeed,
                    allowance: AnimationThresholds.messageVerticalAllowance,
                    window: TimeWindow(
                        from: .event(ChatEvent.open.name, .begin),
                        to: .event(ChatEvent.open.name, .end, offset: 0.3)
                    )
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
            ),
            Check(
                "title-visible",
                .visibility(Visibility(
                    elements: "title.detail",
                    window: open
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
            ),
            Check(
                "messages-visible",
                .visibility(Visibility(
                    elements: "message.*",
                    window: open
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
            ),
            Check(
                "messages-inside-window",
                .visibility(Visibility(
                    elements: "message.*",
                    window: settled,
                    container: "window",
                    containerAxes: .horizontal
                ))
            ),
            Check(
                "bubbles-no-overlap",
                .noOverlap(NoOverlap(
                    elements: "message.*",
                    window: TimeWindow(
                        from: .event(ChatEvent.open.name, .begin),
                        to: .traceEnd
                    )
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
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
            Check(
                "no-work-after-open",
                .quiescence(Quiescence(
                    events: [ChatEvent.messageSize.selector, "list.row.*"],
                    window: settled
                ))
            ),
            Check(
                "panes-still-after-open",
                .quiescence(Quiescence(
                    stillElements: "message.*",
                    tolerance: 0.5,
                    window: settled
                ))
            ),
            Check(
                "main-thread-during-open",
                .callbackGaps(CallbackGaps(
                    window: open,
                    maximumInterval: AnimationThresholds.callbackInterval
                ))
            ),
            Check(
                "main-thread-during-selection",
                .callbackGaps(CallbackGaps(
                    window: TimeWindow(
                        from: .event("scenario.step", .instant),
                        to: .event(ChatEvent.open.name, .begin, offset: 0.1)
                    ),
                    maximumInterval: AnimationThresholds.callbackInterval
                ))
            ),
            Check(
                "title-still-after-open",
                required: false,
                .quiescence(Quiescence(
                    stillElements: "title.detail",
                    tolerance: 0.5,
                    window: settled
                ))
            ),
            Check(
                "open-duration",
                requirements: Requirements(slowAnimations: .disabled),
                .intervalDuration(IntervalDuration(
                    name: ChatEvent.open.name,
                    maximum: AnimationThresholds.openDuration
                ))
            ),
        ]
    }

    static var openThenClose: [Check] {
        [
            Check(
                "closed-state",
                .finalState(FinalState(
                    at: .traceEnd,
                    state: [
                        ChatStateKey.listSelection.rawValue: "none",
                        ChatStateKey.detailConversation.rawValue: "none",
                        ChatStateKey.conversationSelected.rawValue: "false",
                        ChatStateKey.pendingConversation.rawValue: "none",
                        ChatStateKey.sidebar.rawValue: "visible",
                        ChatStateKey.detailTitle.rawValue: "none",
                    ],
                    // A title that cannot be found is not evidence that it is gone, so the
                    // closed title is judged from app state above.
                    elements: [ElementExpectation(id: "list", visible: true)],
                    stableFor: 0.8
                ))
            ),
            Check(
                "no-work-after-close",
                .quiescence(Quiescence(
                    events: [ChatEvent.messageSize.selector, "list.row.*", "transition.*"],
                    window: TimeWindow(
                        from: .event(
                            ChatEvent.sidebar.name,
                            .end,
                            occurrence: -1,
                            offset: 0.05
                        ),
                        to: .traceEnd
                    )
                ))
            ),
        ]
    }

    static var switchDuringOpen: [Check] {
        [
            Check(
                "switched-state",
                .finalState(FinalState(
                    at: .traceEnd,
                    state: [
                        ChatStateKey.listSelection.rawValue: "Jamie Chen",
                        ChatStateKey.detailConversation.rawValue: "Jamie Chen",
                        ChatStateKey.detailTitle.rawValue: "Jamie Chen",
                        ChatStateKey.conversationSelected.rawValue: "true",
                        ChatStateKey.pendingConversation.rawValue: "none",
                    ],
                    elements: [ElementExpectation(id: "title.detail", visible: true)],
                    stableFor: 0.8
                ))
            ),
            Check(
                "title-visible-after-switch",
                .visibility(Visibility(
                    elements: "title.detail",
                    window: settled
                ))
            ),
            Check(
                "title-still-after-switch",
                .quiescence(Quiescence(
                    stillElements: "title.detail",
                    tolerance: 0.5,
                    window: settled
                ))
            ),
        ]
    }

    static var rotateDuringOpen: [Check] {
        // Only meaningful when the rotation lands while the open is still running.
        let rotatedDuringOpen = EventSequence([
            .init(ChatEvent.open.name),
            .init("state", [ChatStateKey.orientation.rawValue: "portrait"]),
            .init(ChatEvent.open.name),
        ])
        return [
            Check(
                "conversation-kept-after-rotation",
                requirements: Requirements(precondition: rotatedDuringOpen),
                .finalState(FinalState(
                    at: .traceEnd,
                    state: [
                        ChatStateKey.placement.rawValue: "tabBar",
                        ChatStateKey.compactDetail.rawValue: "Alex Morgan",
                    ],
                    stableFor: 0.8
                ))
            ),
        ]
    }

    static var performance: [Check] {
        let device = Requirements(
            device: .physical,
            slowAnimations: .disabled,
            runKind: .performance
        )
        var instruments = device
        instruments.precondition = EventSequence([.init(InstrumentsImport.marker)])
        return [
            Check(
                "open-duration",
                requirements: device,
                .intervalDuration(IntervalDuration(
                    name: ChatEvent.open.name,
                    maximum: AnimationThresholds.openDuration
                ))
            ),
            Check(
                "main-thread-during-open",
                requirements: device,
                .callbackGaps(CallbackGaps(
                    window: open,
                    maximumInterval: AnimationThresholds.callbackInterval
                ))
            ),
            Check(
                "sizing-work",
                requirements: device,
                .eventBudget(EventBudget(
                    name: ChatEvent.messageSize.selector,
                    window: .wholeTrace,
                    maximumDuplicates: 0,
                    minimumCount: 1
                ))
            ),
            // Imported from an Animation Hitches recording with `animation-testing import-instruments`.
            Check(
                "hitches-during-open",
                requirements: instruments,
                .eventBudget(EventBudget(
                    name: "instruments.hitches",
                    window: open,
                    maximumTotalDuration: AnimationThresholds.hitchTimeDuringOpen
                ))
            ),
            Check(
                "hangs-during-open",
                requirements: instruments,
                .eventBudget(EventBudget(
                    name: "instruments.potential-hangs",
                    window: open,
                    maximumTotalDuration: AnimationThresholds.hangTimeDuringOpen
                ))
            ),
        ]
    }
}
