import AnimationTesting

extension AnimationScenario.Checks {
    static var expandRestore: [Check] {
        let expanding = TimeWindow(
            from: .event(ChatEvent.detailSize.name, .begin),
            to: .event(ChatEvent.detailSize.name, .end)
        )
        let resizing = TimeWindow(
            from: expanding.start,
            to: .traceEnd
        )
        let restored = TimeWindow(
            from: .event(ChatEvent.detailSize.name, .end, occurrence: 1, offset: 0.05),
            to: .traceEnd
        )
        return [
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
                    name: ChatEvent.textClipped.selector,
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
                        from: .event(ChatEvent.detailSize.name, .end, offset: 0.05),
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
                    events: [ChatEvent.messageSize.selector, "list.row.*"],
                    window: restored
                ))
            ),
        ]
    }

    static var expandReverse: [Check] {
        let last = TimeWindow(
            from: .event(ChatEvent.detailSize.name, .end, occurrence: -1, offset: 0.05),
            to: .traceEnd
        )
        return [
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
                    name: ChatEvent.textClipped.selector,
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
    }

    /// The text of the reflowing sample message keeps its distance from its bubble's edge.
    private static func sidePadding(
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
}
