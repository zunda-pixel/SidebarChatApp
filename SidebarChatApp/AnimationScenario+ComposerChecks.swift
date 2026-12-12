import AnimationTesting

extension AnimationScenario.Checks {
    static var sendMessage: [Check] {
        let sending = TimeWindow(
            from: .event(ChatEvent.messageSend.name, .instant),
            to: .traceEnd
        )
        let sent = TimeWindow(
            from: .event(ChatEvent.messageSend.name, .instant, offset: 1.2),
            to: .traceEnd
        )
        return [
            Check(
                "sent-state",
                .finalState(FinalState(
                    at: .traceEnd,
                    state: Self.openedState("Alex Morgan").merging([
                        ChatStateKey.messages.rawValue: "\(AnimationThresholds.sampleMessageCount + 1)"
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
    }

    static var typeDraft: [Check] {
        [
            Check(
                "typing-leaves-rows-alone",
                .quiescence(Quiescence(
                    events: ["list.row.*", ChatEvent.messageSize.selector],
                    window: TimeWindow(
                        from: .event("scenario.step", .instant, occurrence: 1),
                        to: .traceEnd
                    )
                ))
            ),
        ]
    }
}
