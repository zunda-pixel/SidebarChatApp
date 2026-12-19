import AnimationTesting

extension AnimationScenario.Checks {
    static var expandRestoreInHistory: [Check] {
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
        return [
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
                    name: ChatEvent.textClipped.selector,
                    window: .wholeTrace,
                    maximumCount: 0
                ))
            ),
        ]
    }

    static var expandRestoreAtOldest: [Check] {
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
        return [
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
                    name: ChatEvent.textClipped.selector,
                    window: .wholeTrace,
                    maximumCount: 0
                ))
            ),
        ]
    }
}
