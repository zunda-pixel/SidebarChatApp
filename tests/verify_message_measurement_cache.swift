// Compile on macOS using the app's Release optimization settings.
// swiftc -swift-version 6 -O -whole-module-optimization \
//     SidebarChatApp/{ChatMessageSession,MessageMeasurementCache}.swift \
//     tests/verify_message_measurement_cache.swift -o /tmp/check-measurements
// Run /usr/bin/time -l /tmp/check-measurements with and without --baseline.
// This compares cache behavior, leaving UIKit text sizing to Animation Testing.
import Foundation

@main
enum MeasurementCacheCheck {
    struct Layout: Hashable {
        let width: CGFloat
        let maximumBubbleWidth: CGFloat
        let trailingInset: CGFloat = 0
        let font: NSString = "body"
        let scale: CGFloat = 3
        let layoutDirection: Int = 0
    }

    struct OriginalKey: Hashable {
        let message: ChatMessage.ID
        let layout: Layout
    }

    static func main() {
        let baseline = CommandLine.arguments.contains("--baseline")
        let session = ChatMessageSession()
        let first = session.conversations[0]
        let second = session.conversations[1]
        var history = session.history(for: first)
        let other = session.history(for: second)
        for index in 0..<252 {
            history.append(session.send("Reply \(index)", in: first.id)!)
        }

        var original: [OriginalKey: CGSize] = [:]
        var cache = MessageMeasurementCache<Layout>()
        var calls = 0
        var misses = 0

        func visit(_ pixel: Int, rows: [ChatMessage]) {
            let width = 567 - CGFloat(pixel) / 3
            let layout = Layout(width: width, maximumBubbleWidth: floor((width + 20) * 0.8))
            for (index, row) in rows.enumerated() {
                calls += 1
                let expected = CGSize(width: width, height: 38 + CGFloat(index) / 3)
                let result: CGSize
                if baseline {
                    let key = OriginalKey(message: row.id, layout: layout)
                    if let cached = original[key] {
                        result = cached
                    } else {
                        misses += 1
                        original[key] = expected
                        result = expected
                    }
                } else {
                    result = cache.size(for: row.id, layout: layout) {
                        misses += 1
                        return expected
                    }
                }
                precondition(result.width == expected.width && result.height == expected.height)
            }
        }

        // Sweep one physical pixel at a time from a 280 pt list to half of 951 pt.
        for pixel in 0..<587 {
            visit(pixel, rows: history)
            visit(pixel, rows: history)
        }
        precondition(misses == 587 * history.count)
        let retained = baseline ? original.count : cache.count
        precondition(retained == (baseline ? 587 : 8) * history.count)

        // Touch the least recent width, add a new width, switch conversations and reopen.
        visit(579, rows: history)
        visit(587, rows: history)
        visit(579, rows: other)
        visit(579, rows: history)
        precondition(misses == 588 * history.count + other.count)
        print("retained after sweep = \(retained), hits = \(calls - misses), misses = \(misses)")

        session.deleteMessage(history.last!.id, in: first.id)
        cache.discard(history.removeLast().id)
        if !baseline { precondition(cache.count == 8 * history.count + other.count) }
        session.deleteConversations([second.id])
        cache.discardDeletedMessages(in: session)
        if !baseline { precondition(cache.count == 8 * history.count) }
        let before = misses
        visit(579, rows: history)
        precondition(misses == before)
        visit(580, rows: history)
        precondition(misses == before + (baseline ? 0 : history.count))
        print("retained after deletions = \(baseline ? original.count : cache.count)")
        print("misses revisiting the evicted width = \(misses - before)")
    }
}
