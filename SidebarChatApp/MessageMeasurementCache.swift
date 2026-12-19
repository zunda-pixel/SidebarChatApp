import Foundation

/// Keep entire layouts together so revisiting a width can reuse every row.
/// A divider drag can otherwise leave a full history behind for each pixel.
struct MessageMeasurementCache<Layout: Equatable> {
    private struct Measurements {
        let layout: Layout
        var rows: [ChatMessage.ID: CGSize]
    }

    // Leave room for split, expanded and the intermediate widths UIKit visits
    // when closing and reopening the sidebar. The most recent layout is last.
    private let layoutLimit = 8
    private var recent: [Measurements] = []
    private var deletionGeneration = 0

    var count: Int { recent.reduce(0) { $0 + $1.rows.count } }

    mutating func size(
        for message: ChatMessage.ID,
        layout: Layout,
        measure: () -> CGSize
    ) -> CGSize {
        if recent.last?.layout != layout {
            if let index = recent.lastIndex(where: { $0.layout == layout }) {
                let previous = recent.remove(at: index)
                recent.append(previous)
            } else {
                if recent.count == layoutLimit { recent.removeFirst() }
                // A new width normally measures the same rows as the preceding width.
                let rows = Dictionary<ChatMessage.ID, CGSize>(
                    minimumCapacity: recent.last?.rows.count ?? 0
                )
                recent.append(Measurements(layout: layout, rows: rows))
            }
        }
        let current = recent.count - 1
        if let cached = recent[current].rows[message] { return cached }
        let size = measure()
        recent[current].rows[message] = size
        return size
    }

    /// Delete a single row without scanning all histories during the animation.
    mutating func discard(_ message: ChatMessage.ID) {
        for index in recent.indices {
            recent[index].rows[message] = nil
        }
    }

    /// Catch up with deletions from other panes when opening or closing a conversation.
    mutating func discardDeletedMessages(in session: ChatMessageSession) {
        guard deletionGeneration != session.deletionGeneration else { return }
        deletionGeneration = session.deletionGeneration
        guard !recent.isEmpty else { return }
        let remaining = session.messageIDs
        for index in recent.indices {
            recent[index].rows = recent[index].rows.filter { remaining.contains($0.key) }
        }
    }
}
