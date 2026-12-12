import AnimationTesting
import UIKit

extension AnimationScenario {
    /// Events-only runs for performance. Judged only on a physical device at normal speed;
    /// simulator traces report these checks as unsupported.
    var performanceSuite: CheckSuite {
        let device = Requirements(
            device: .physical,
            slowAnimations: .disabled,
            runKind: .performance
        )
        var instruments = device
        instruments.precondition = EventSequence([.init(InstrumentsImport.marker)])
        let open = TimeWindow(
            from: .event("transition.open", .begin),
            to: .event("transition.open", .end)
        )
        return CheckSuite(
            id: rawValue + "-performance",
            checks: [
                Check(
                    "open-duration",
                    requirements: device,
                    .intervalDuration(IntervalDuration(
                        name: "transition.open",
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
                        name: "message.size",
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
        )
    }

    var suite: CheckSuite {
        let open = TimeWindow(
            from: .event("transition.open", .begin),
            to: .event("transition.open", .end)
        )
        let settled = TimeWindow(
            from: .event("transition.open", .end, offset: 0.05),
            to: .traceEnd
        )
        switch self {
        case .contactTitle, .contactTitleExpanded:
            let expanded = self == .contactTitleExpanded
            let opening = expanded ? 2 : 1
            let closing = opening + 1
            // Measure the real native-host handoff, independently of column-swap cost
            // and animation speed. The frame after reparenting is part of each window.
            let windows: [(String, TimeWindow)] = (0...1).map { occurrence in
                (
                    occurrence == 0 ? "opening" : "closing",
                    TimeWindow(
                        from: .event(
                            "title.hostRestore",
                            .begin,
                            occurrence: occurrence,
                            offset: -0.05
                        ),
                        to: .event("title.hostRestore", .end, occurrence: occurrence, offset: 0.8)
                    )
                )
            }
            let states = [
                Check(
                    "contact-opened",
                    .finalState(FinalState(
                        at: Self.step(closing, offset: -0.05),
                        state: ["contactShown": "true", "titleAlignmentActive": "false"],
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
                            "contactShown": "false",
                            "titleAlignmentActive": "false"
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
                        to: .event("title.hostRestore", .begin, occurrence: 1)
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
            return CheckSuite(
                id: rawValue,
                checks: states + grip + windows.flatMap { phase, window in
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
            )
        case .openConversation:
            return CheckSuite(
                id: rawValue,
                checks: [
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
                                from: .event("transition.open", .begin),
                                to: .event("transition.open", .end, offset: 0.3)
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
                                from: .event("transition.open", .begin),
                                to: .traceEnd
                            )
                        ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
                    ),
                    Check(
                        "sizing-no-repeats",
                        .eventBudget(EventBudget(
                            name: "message.size",
                            window: .wholeTrace,
                            maximumDuplicates: 0,
                            minimumCount: 1
                        ))
                    ),
                    Check(
                        "no-work-after-open",
                        .quiescence(Quiescence(
                            events: ["message.size", "list.row.*"],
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
                                to: .event("transition.open", .begin, offset: 0.1)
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
                            name: "transition.open",
                            maximum: AnimationThresholds.openDuration
                        ))
                    ),
                ]
            )
        case .openThenClose:
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "closed-state",
                        .finalState(FinalState(
                            at: .traceEnd,
                            state: [
                                "listSelection": "none",
                                "detailConversation": "none",
                                "conversationSelected": "false",
                                "pendingConversation": "none",
                                "sidebar": "visible",
                                "detailTitle": "none",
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
                            events: ["message.size", "list.row.*", "transition.*"],
                            window: TimeWindow(
                                from: .event(
                                    "transition.sidebar",
                                    .end,
                                    occurrence: -1,
                                    offset: 0.05
                                ),
                                to: .traceEnd
                            )
                        ))
                    ),
                ]
            )
        case .switchDuringOpen:
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "switched-state",
                        .finalState(FinalState(
                            at: .traceEnd,
                            state: [
                                "listSelection": "Jamie Chen",
                                "detailConversation": "Jamie Chen",
                                "detailTitle": "Jamie Chen",
                                "conversationSelected": "true",
                                "pendingConversation": "none",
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
                ]
            )
        case .rotateDuringOpen:
            // Only meaningful when the rotation lands while the open is still running.
            let rotatedDuringOpen = EventSequence([
                .init("transition.open"),
                .init("state", ["orientation": "portrait"]),
                .init("transition.open"),
            ])
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "conversation-kept-after-rotation",
                        requirements: Requirements(precondition: rotatedDuringOpen),
                        .finalState(FinalState(
                            at: .traceEnd,
                            state: ["placement": "tabBar", "compactDetail": "Alex Morgan"],
                            stableFor: 0.8
                        ))
                    ),
                ]
            )
        case .openScrub, .openScrubCurved:
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "scrub-display-next-commit",
                        .scrubProgress(ScrubProgress(
                            animator: "transition.open",
                            element: "divider",
                            edge: .midX,
                            samplePoint: .nextCommit,
                            tolerance: 1
                        ))
                    ),
                    Check(
                        "scrub-display-after-flush",
                        required: false,
                        .scrubProgress(ScrubProgress(
                            animator: "transition.open",
                            element: "divider",
                            edge: .midX,
                            samplePoint: .afterFlush,
                            tolerance: 1
                        ))
                    ),
                    Check(
                        "scrub-display-immediate",
                        required: false,
                        .scrubProgress(ScrubProgress(
                            animator: "transition.open",
                            element: "divider",
                            edge: .midX,
                            samplePoint: .immediate,
                            tolerance: 1
                        ))
                    ),
                    Check(
                        "animator-states",
                        .eventSequence(EventSequence([
                            .init("animator.state", ["state": "active", "running": "false"]),
                            .init("animator.scrub", ["fraction": "1.0"]),
                            .init("animator.state", ["state": "stopped"]),
                            .init("animator.completion", ["position": "end"]),
                            .init("animator.state", ["state": "inactive"]),
                        ]))
                    ),
                ] + Self.drivenOpenChecks
            )
        case .openReverse:
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "animator-states",
                        .eventSequence(EventSequence([
                            .init(
                                "animator.state",
                                ["state": "active", "running": "true", "reversed": "false"]
                            ),
                            .init("animator.reverse", ["reversed": "true"]),
                            .init(
                                "animator.state",
                                ["state": "active", "running": "true", "reversed": "true"]
                            ),
                            .init("animator.reverse", ["reversed": "false"]),
                            .init(
                                "animator.state",
                                ["state": "active", "running": "true", "reversed": "false"]
                            ),
                            .init("animator.completion", ["position": "end"]),
                            .init("animator.state", ["state": "inactive"]),
                        ]))
                    ),
                ] + Self.drivenOpenChecks
            )
        case .closeThenReopen:
            let closing = TimeWindow(
                from: .event("transition.sidebar", .begin),
                to: .event("transition.sidebar", .end)
            )
            let reopening = TimeWindow(
                from: .event("transition.sidebar", .begin, occurrence: 1),
                to: .event("transition.sidebar", .end, occurrence: 1)
            )
            let reopened = TimeWindow(
                from: .event("transition.sidebar", .end, occurrence: 1, offset: 0.05),
                to: .traceEnd
            )
            return CheckSuite(
                id: rawValue,
                checks: [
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
                                to: .event("transition.sidebar", .end, offset: -0.05)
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
                            name: "message.size",
                            window: .wholeTrace,
                            maximumDuplicates: 0,
                            minimumCount: 1
                        ))
                    ),
                    Self.sizingBudget(84),
                    Check(
                        "no-work-after-reopen",
                        .quiescence(Quiescence(
                            events: ["message.size", "list.row.*"],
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
            )
        case .reselectDuringClose:
            let last = TimeWindow(
                from: .event("transition.sidebar", .end, occurrence: -1, offset: 0.05),
                to: .traceEnd
            )
            // Deselecting and reselecting block the main thread back to back, so the reversal is
            // observed from the second sidebar change.
            let reversing = TimeWindow(
                from: .event("transition.sidebar", .begin, occurrence: 1),
                to: .traceEnd
            )
            return CheckSuite(
                id: rawValue,
                checks: [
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
                            events: ["message.size", "list.row.*"],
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
            )
        case .expandRestore:
            let expanding = TimeWindow(
                from: .event("transition.detailSize", .begin),
                to: .event("transition.detailSize", .end)
            )
            let resizing = TimeWindow(
                from: expanding.start,
                to: .traceEnd
            )
            let restored = TimeWindow(
                from: .event("transition.detailSize", .end, occurrence: 1, offset: 0.05),
                to: .traceEnd
            )
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "expanded-state",
                        .finalState(FinalState(
                            at: Self.step(2, offset: -0.05),
                            state: Self.openedState("Alex Morgan", expanded: true),
                            stableFor: 0.5
                        ))
                    ),
                    Check(
                        "restored-state",
                        .finalState(FinalState(
                            at: .traceEnd,
                            state: Self.openedState("Alex Morgan"),
                            elements: [
                                ElementExpectation(id: "title.detail", visible: true),
                                ElementExpectation(id: "list", visible: true)
                            ],
                            stableFor: 0.8
                        ))
                    ),
                    // Wider bubbles need fewer lines. The rows close up and open again with the pane,
                    // without a step when the resize starts or ends.
                    Self.noVerticalJump(
                        "messages-no-vertical-jump-expanding",
                        TimeWindow(
                            from: expanding.start,
                            to: Self.step(2, offset: -0.05)
                        ),
                        speed: AnimationThresholds.resizeVerticalSpeed,
                        interiorGap: AnimationThresholds.resizeSampleGap
                    ),
                    Self.noVerticalJump(
                        "messages-no-vertical-jump-restoring",
                        TimeWindow(
                            from: Self.step(2, offset: -0.05),
                            to: .traceEnd
                        ),
                        speed: AnimationThresholds.resizeVerticalSpeed,
                        interiorGap: AnimationThresholds.resizeSampleGap
                    ),
                    Check(
                        "text-fits-its-bubble",
                        .eventBudget(EventBudget(
                            name: "message.text.clipped",
                            window: .wholeTrace,
                            maximumCount: 0
                        ))
                    ),
                    // Message 25 wraps onto two lines in the split layout and fits on one when expanded.
                    Self.sidePadding(
                        "text-leading-padding",
                        .minX,
                        AnimationThresholds.bubbleTextInset,
                        resizing
                    ),
                    Self.sidePadding(
                        "text-trailing-padding",
                        .maxX,
                        -AnimationThresholds.bubbleTextInset,
                        resizing
                    ),
                    Check(
                        "rows-follow-the-resize",
                        .continuity(Continuity(
                            elements: "message.*",
                            edge: .height,
                            maximumSpeed: AnimationThresholds.resizeVerticalSpeed,
                            allowance: AnimationThresholds.messageVerticalAllowance,
                            window: resizing
                        ).sampling(
                            leadingGap: AnimationThresholds.leadingSampleDelay,
                            interiorGap: AnimationThresholds.resizeSampleGap
                        ))
                    ),
                    Check(
                        "title-visible",
                        .visibility(Visibility(
                            elements: "title.detail",
                            window: resizing
                        ).sampling(
                            leadingGap: AnimationThresholds.leadingSampleDelay,
                            interiorGap: AnimationThresholds.resizeSampleGap
                        ))
                    ),
                    Check(
                        "messages-visible",
                        .visibility(Visibility(
                            elements: "message.*",
                            window: resizing
                        ).sampling(
                            leadingGap: AnimationThresholds.leadingSampleDelay,
                            interiorGap: AnimationThresholds.resizeSampleGap
                        ))
                    ),
                    Check(
                        "messages-inside-window",
                        .visibility(Visibility(
                            elements: "message.*",
                            window: resizing,
                            container: "window",
                            containerAxes: .horizontal
                        ).sampling(
                            leadingGap: AnimationThresholds.leadingSampleDelay,
                            interiorGap: AnimationThresholds.resizeSampleGap
                        ))
                    ),
                    Check(
                        "bubbles-no-overlap",
                        .noOverlap(NoOverlap(
                            elements: "message.*",
                            window: resizing
                        ).sampling(
                            leadingGap: AnimationThresholds.leadingSampleDelay,
                            interiorGap: AnimationThresholds.resizeSampleGap
                        ))
                    ),
                    Check(
                        "bubbles-no-overlap-expanded",
                        .noOverlap(NoOverlap(
                            elements: "message.*",
                            window: TimeWindow(
                                from: .event("transition.detailSize", .end, offset: 0.05),
                                to: Self.step(2, offset: -0.05)
                            )
                        ))
                    ),
                    Check(
                        "bubbles-no-overlap-restored",
                        .noOverlap(NoOverlap(elements: "message.*", window: restored))
                    ),
                    Self.sizingBudget(168),
                    Check(
                        "panes-still-after-restore",
                        .quiescence(Quiescence(
                            stillElements: "message.*",
                            tolerance: 0.5,
                            window: restored
                        ))
                    ),
                    Check(
                        "no-work-after-restore",
                        .quiescence(Quiescence(
                            events: ["message.size", "list.row.*"],
                            window: restored
                        ))
                    ),
                ]
            )
        case .expandRestoreInHistory:
            // Message 21 is the row above the composer. Newer rows under the composer change height,
            // and the row being read stays where it is.
            func rowInPlace(_ id: String, from start: TimeAnchor, to end: TimeAnchor) -> Check {
                Check(
                    id,
                    .relativePosition(RelativePosition(
                        subject: "message.21",
                        .maxY,
                        reference: "composer",
                        .minY,
                        expected: .value(AnimationThresholds.readingRowAboveComposer),
                        tolerance: 1.5,
                        window: TimeWindow(
                            from: start,
                            to: end
                        )
                    ).sampling(
                        leadingGap: AnimationThresholds.leadingSampleDelay,
                        interiorGap: AnimationThresholds.resizeSampleGap
                    ))
                )
            }
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "restored-state",
                        .finalState(FinalState(
                            at: .traceEnd,
                            state: Self.openedState("Alex Morgan"),
                            elements: [ElementExpectation(id: "title.detail", visible: true)],
                            stableFor: 0.8
                        ))
                    ),
                    rowInPlace(
                        "reading-row-in-place-before",
                        from: Self.step(1, offset: 0.2),
                        to: Self.step(2, offset: -0.05)
                    ),
                    rowInPlace("reading-row-in-place-resizing", from: Self.step(2), to: .traceEnd),
                    Check(
                        "text-fits-its-bubble",
                        .eventBudget(EventBudget(
                            name: "message.text.clipped",
                            window: .wholeTrace,
                            maximumCount: 0
                        ))
                    ),
                ]
            )
        case .expandRestoreAtOldest:
            // The oldest message stays below the title before, during and after the resize.
            func oldestInPlace(_ id: String, from start: TimeAnchor, to end: TimeAnchor) -> Check {
                Check(
                    id,
                    .relativePosition(RelativePosition(
                        subject: "message.0",
                        .minY,
                        reference: "title.detail",
                        .maxY,
                        expected: .value(AnimationThresholds.oldestMessageBelowTitle),
                        tolerance: 1,
                        window: TimeWindow(
                            from: start,
                            to: end
                        )
                    ).sampling(
                        leadingGap: AnimationThresholds.leadingSampleDelay,
                        interiorGap: AnimationThresholds.resizeSampleGap
                    ))
                )
            }
            func noJump(_ elements: String, required: Bool = true) -> Check {
                Self.noVerticalJump(
                    "no-vertical-jump-\(elements)",
                    TimeWindow(
                        from: Self.step(2, offset: -0.05),
                        to: .traceEnd
                    ),
                    elements: elements,
                    required: required,
                    speed: AnimationThresholds.resizeVerticalSpeed,
                    interiorGap: AnimationThresholds.resizeSampleGap
                )
            }
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "restored-state",
                        .finalState(FinalState(
                            at: .traceEnd,
                            state: Self.openedState("Alex Morgan"),
                            elements: [ElementExpectation(id: "title.detail", visible: true)],
                            stableFor: 0.8
                        ))
                    ),
                    oldestInPlace(
                        "oldest-message-in-place-before",
                        from: Self.step(1, offset: 0.2),
                        to: Self.step(2, offset: -0.05)
                    ),
                    oldestInPlace(
                        "oldest-message-in-place-resizing",
                        from: Self.step(2),
                        to: .traceEnd
                    ),
                    // The long third message, a row in the middle and one above the composer.
                    noJump("message.2"),
                    noJump("message.4"),
                    noJump("message.9"),
                    // New rows have UIKit display lifetimes shorter than the complete resize scenario.
                    noJump("message.*"),
                    Check(
                        "text-fits-its-bubble",
                        .eventBudget(EventBudget(
                            name: "message.text.clipped",
                            window: .wholeTrace,
                            maximumCount: 0
                        ))
                    ),
                ]
            )
        case .expandReverse:
            let last = TimeWindow(
                from: .event("transition.detailSize", .end, occurrence: -1, offset: 0.05),
                to: .traceEnd
            )
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "restored-state",
                        .finalState(FinalState(
                            at: .traceEnd,
                            state: Self.openedState("Alex Morgan"),
                            elements: [
                                ElementExpectation(id: "title.detail", visible: true),
                                ElementExpectation(id: "list", visible: true)
                            ],
                            stableFor: 0.8
                        ))
                    ),
                    Self.noVerticalJump(
                        "messages-no-vertical-jump",
                        TimeWindow(
                            from: Self.step(1),
                            to: .traceEnd
                        ),
                        speed: AnimationThresholds.resizeVerticalSpeed,
                        interiorGap: AnimationThresholds.resizeSampleGap
                    ),
                    Check(
                        "text-fits-its-bubble",
                        .eventBudget(EventBudget(
                            name: "message.text.clipped",
                            window: .wholeTrace,
                            maximumCount: 0
                        ))
                    ),
                    // The rows take their new heights when a resize starts, so the reversal measures them again.
                    Self.sizingBudget(168),
                    Check(
                        "messages-inside-window",
                        .visibility(Visibility(
                            elements: "message.*",
                            window: TimeWindow(
                                from: Self.step(1),
                                to: .traceEnd
                            ),
                            container: "window",
                            containerAxes: .horizontal
                        ).sampling(
                            leadingGap: AnimationThresholds.leadingSampleDelay,
                            interiorGap: AnimationThresholds.resizeSampleGap
                        ))
                    ),
                    Check(
                        "bubbles-no-overlap",
                        .noOverlap(NoOverlap(elements: "message.*", window: last))
                    ),
                    Check(
                        "panes-still-after-restore",
                        .quiescence(Quiescence(
                            stillElements: "message.*",
                            tolerance: 0.5,
                            window: last
                        ))
                    ),
                ]
            )
        case .sendMessage:
            let sending = TimeWindow(
                from: .event("message.send", .instant),
                to: .traceEnd
            )
            let sent = TimeWindow(
                from: .event("message.send", .instant, offset: 1.2),
                to: .traceEnd
            )
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "sent-state",
                        .finalState(FinalState(
                            at: .traceEnd,
                            state: Self.openedState("Alex Morgan").merging([
                                "messages": "\(AnimationThresholds.sampleMessageCount + 1)"
                            ]) { $1 },
                            stableFor: 0.8
                        ))
                    ),
                    Check(
                        "bubbles-no-overlap",
                        .noOverlap(NoOverlap(elements: "message.*", window: sent))
                    ),
                    // The newest bubbles stay on screen throughout; older ones scroll out as the new one arrives.
                    Check(
                        "messages-move-smoothly",
                        .continuity(Continuity(
                            elements: "message.2*",
                            edge: .minY,
                            maximumSpeed: AnimationThresholds.sendVerticalSpeed,
                            allowance: AnimationThresholds.messageVerticalAllowance,
                            window: sending,
                            minimumCoverage: 0.5
                        ))
                    ),
                    Self.sizingBudget(57),
                    Check(
                        "messages-inside-window",
                        .visibility(Visibility(
                            elements: "message.*",
                            window: sent,
                            container: "window",
                            containerAxes: .horizontal
                        ))
                    ),
                    Check(
                        "composer-still",
                        .quiescence(Quiescence(
                            stillElements: "composer",
                            tolerance: 0.5,
                            window: sending
                        ))
                    ),
                    Check(
                        "panes-still-after-send",
                        .quiescence(Quiescence(
                            stillElements: "message.*",
                            tolerance: 0.5,
                            window: sent
                        ))
                    ),
                    Check(
                        "no-list-work-after-send",
                        .quiescence(Quiescence(events: ["list.row.*"], window: sent))
                    ),
                ]
            )
        case .typeDraft:
            return CheckSuite(
                id: rawValue,
                checks: [
                    Check(
                        "typing-leaves-rows-alone",
                        .quiescence(Quiescence(
                            events: ["list.row.*", "message.size"],
                            window: TimeWindow(
                                from: .event("scenario.step", .instant, occurrence: 1),
                                to: .traceEnd
                            )
                        ))
                    ),
                ]
            )
        }
    }
}

extension AnimationScenario {
    fileprivate static func step(_ index: Int, offset: Double = 0) -> TimeAnchor {
        .event("scenario.step", .instant, occurrence: index, offset: offset)
    }

    fileprivate static let closedState = [
        "listSelection": "none",
        "detailConversation": "none",
        "conversationSelected": "false",
        "pendingConversation": "none",
        "sidebar": "visible",
        "detailTitle": "none",
        "detailExpanded": "false",
    ]

    fileprivate static func openedState(
        _ title: String,
        expanded: Bool = false
    ) -> [String: String] {
        [
            "listSelection": title,
            "detailConversation": title,
            "detailTitle": title,
            "conversationSelected": "true",
            "pendingConversation": "none",
            "sidebar": "hidden",
            "detailExpanded": "\(expanded)",
        ]
    }

    fileprivate static func noVerticalJump(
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
    fileprivate static func gripOnDivider(_ id: String, _ window: TimeWindow) -> Check {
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
    fileprivate static func gripOnLine(_ id: String, _ window: TimeWindow) -> Check {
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

    /// The text of the reflowing sample message keeps its distance from its bubble's edge.
    fileprivate static func sidePadding(
        _ id: String,
        _ edge: Edge,
        _ expected: Double,
        _ window: TimeWindow
    ) -> Check {
        Check(
            id,
            .relativePosition(RelativePosition(
                subject: "text.25",
                edge,
                reference: "message.25",
                edge,
                expected: .value(expected),
                tolerance: 1,
                window: window
            ).sampling(
                leadingGap: AnimationThresholds.leadingSampleDelay,
                interiorGap: AnimationThresholds.resizeSampleGap
            ))
        )
    }

    /// Checks shared by the scenarios that drive the open animator.
    fileprivate static var drivenOpenChecks: [Check] {
        let completion = TimeWindow(
            from: .event("transition.open", .begin),
            to: .event("animator.completion", .instant)
        )
        return [
            // UIKit animates the navigation title on its own clock, so the title does not
            // follow a paused or reversed animator. Reported, not required. See the README.
            Check(
                "title-within-baseline-envelope",
                required: false,
                .relativePosition(RelativePosition(
                    subject: "title.detail",
                    .minX,
                    reference: "divider",
                    .midX,
                    expected: .value(AnimationThresholds.titleEnvelopeCenter),
                    tolerance: AnimationThresholds.titleEnvelopeHalfWidth,
                    window: completion
                ).sampling(leadingGap: AnimationThresholds.leadingSampleDelay))
            ),
            noVerticalJump("messages-no-vertical-jump", completion),
            Check(
                "opened-state",
                .finalState(FinalState(
                    at: .traceEnd,
                    state: openedState("Alex Morgan"),
                    elements: [ElementExpectation(id: "title.detail", visible: true)],
                    stableFor: 0.8
                ))
            ),
        ]
    }

    /// Message measurements are deterministic for a scenario, so more of them means an added layout pass.
    fileprivate static func sizingBudget(_ count: Int) -> Check {
        Check(
            "sizing-within-baseline",
            .eventBudget(EventBudget(
                name: "message.size",
                window: .wholeTrace,
                maximumCount: count,
                minimumCount: 1
            ))
        )
    }
}
