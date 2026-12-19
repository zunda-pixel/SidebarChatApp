import AnimationTesting

extension AnimationScenario.Checks {
    static var openScrub: [Check] {
        [
            Check(
                "scrub-display-next-commit",
                .scrubProgress(ScrubProgress(
                    animator: ChatEvent.open.name,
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
                    animator: ChatEvent.open.name,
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
                    animator: ChatEvent.open.name,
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
    }

    static var openReverse: [Check] {
        [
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
    }

    /// Checks shared by the scenarios that drive the open animator.
    private static var drivenOpenChecks: [Check] {
        let completion = TimeWindow(
            from: .event(ChatEvent.open.name, .begin),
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
}
