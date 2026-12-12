import AnimationTesting

/// Applies the existing continuity limits while UIKit actually displays each row.
enum MessageContinuityScopes {
    static func resolve(_ suite: CheckSuite, on trace: AnimationTrace) -> CheckSuite {
        var result = suite
        result.checks = suite.checks.flatMap { check -> [Check] in
            guard check.id == "no-vertical-jump-message.*",
                  case .continuity(let spec) = check.kind else { return [check] }
            var original = check
            original.required = true
            let raw = Evaluator.evaluate(
                CheckSuite(id: suite.id, checks: [original]),
                on: trace
            ).results[0]
            // Scoping must never erase a position jump that the original window detected.
            guard raw.status == .inconclusive,
                  raw.findings.isEmpty,
                  let start = raw.windowStart,
                  let end = raw.windowEnd else { return [original] }
            let frames = trace.frames.filter {
                $0.label == nil && $0.time >= start && $0.time <= end
            }
            let ids = Set(
                frames.flatMap { $0.observations.map(\.id) }.filter(spec.elements.matches)
            )
            guard !ids.isEmpty else { return [original] }
            var active: [String: Set<String>] = [:]
            var began: [String: Double] = [:]
            var spans: [String: [ClosedRange<Double>]] = [:]
            for event in trace.events
                .filter({ $0.name == ChatEvent.messageDisplay.name })
                .sorted(by: { $0.time < $1.time })
            {
                guard let id = event.input["element"],
                      ids.contains(id),
                      let cell = event.input["cell"] else { continue }
                if event.input["phase"] == "begin" {
                    if active[id, default: []].isEmpty { began[id] = event.time }
                    active[id, default: []].insert(cell)
                } else if event.input["phase"] == "end" {
                    guard active[id]?.remove(cell) != nil else { return [original] }
                    if active[id]?.isEmpty == true,
                       let first = began.removeValue(forKey: id),
                       event.time >= first {
                        spans[id, default: []].append(first...event.time)
                    }
                }
            }
            for (id, first) in began where first <= end {
                spans[id, default: []].append(first...end)
            }
            guard ids.allSatisfy({ spans[$0] != nil }) else { return [original] }
            var checks: [Check] = []
            for id in ids.sorted() {
                for (index, span) in spans[id, default: []].enumerated() {
                    let first = max(start, span.lowerBound)
                    let last = min(end, span.upperBound)
                    guard last > first else { continue }
                    var scoped = spec
                    scoped.elements = ElementSelector(id)
                    scoped.window = TimeWindow(
                        from: .traceStart.offset(by: first),
                        to: .traceStart.offset(by: last)
                    )
                    var expanded = original
                    expanded.id = "\(check.id)/\(id)/\(index)"
                    expanded.kind = .continuity(scoped)
                    checks.append(expanded)
                }
            }
            return checks.isEmpty ? [original] : checks
        }
        return result
    }
}
