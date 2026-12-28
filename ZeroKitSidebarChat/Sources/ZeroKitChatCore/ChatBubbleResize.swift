import CoreGraphics
import Foundation
import ZeroKitCore

struct BubbleResize {
    var conversation: Int
    var start: [Int: MessagePlacement]
    var startExpansion: CGFloat
    var targetWidth: CGFloat?
    var targets: [Int: MessagePlacement] = [:]
}

@MainActor
extension ChatScene {
    func beginBubbleResize() {
        guard isSplit, !reduceMotion, let i = index(selected), !lastPlacements.isEmpty,
              lastPlacementConversation == conversations[i].id else {
            bubbleResize = nil
            return
        }
        var start: [Int: MessagePlacement] = [:]
        for p in lastPlacements { start[p.message.id] = p }
        bubbleResize = BubbleResize(conversation: conversations[i].id, start: start,
                                    startExpansion: clamp(expansion.value, 0, 1))
    }

    func messagePlacements(_ c: Conversation, paneWidth: CGFloat) -> [MessagePlacement] {
        guard var resize = bubbleResize, resize.conversation == c.id, isSplit else {
            return c.messages.map { measure($0, paneWidth: paneWidth) }
        }
        if resize.targetWidth == nil {
            let sideX = usesSidebar ? sidebarWidth * (sidebarOpen ? 1 : 0) : 0
            let targetDetail: CGFloat
            if expanded {
                targetDetail = viewport.width - sideX
            } else {
                targetDetail = viewport.width - sideX - preferredListWidth(available: viewport.width - sideX)
            }
            let targetX = viewport.width - targetDetail
            let contentLeft = targetX + 20 + clamp(safe.leading - targetX, 0, safe.leading)
            let contentRight = viewport.width - safe.trailing - 20
            resize.targetWidth = max(40, contentRight - contentLeft) + 40
        }
        let targetWidth = resize.targetWidth ?? paneWidth
        let destination: CGFloat = expanded ? 1 : 0
        let distance = destination - resize.startExpansion
        let progress = abs(distance) < 0.0001
            ? 1 : clamp((clamp(expansion.value, 0, 1) - resize.startExpansion) / distance, 0, 1)

        let available = max(40, paneWidth - 40)
        let limit = max(60, floor(min(paneWidth * 0.80, available)))

        let result = c.messages.map { m -> MessagePlacement in
            let target: MessagePlacement
            if let cached = resize.targets[m.id] {
                target = cached
            } else {
                target = measure(m, paneWidth: targetWidth)
                resize.targets[m.id] = target
            }
            guard let start = resize.start[m.id] else { return target }
            if progress >= 1 { return target }

            // Widen first when the bubble gets shorter, and narrow last when it gets taller,
            // so the text fits while the height changes continuously.
            var widthProgress = progress
            if target.height < start.height - 0.5 {
                widthProgress = min(1, 2 * progress)
            } else if target.height > start.height + 0.5 {
                widthProgress = max(0, 2 * progress - 1)
            }
            var p = target
            p.height = mix(start.height, target.height, progress)
            p.width = min(limit, mix(start.width, target.width, widthProgress))

            if let atlas {
                let size = 17 * fontScale
                let maxWidth = max(16, p.width - 28)
                func fits(_ lines: [String]) -> Bool {
                    lines.allSatisfy {
                        atlas.measureWidth(text: $0, role: .regular, sizePt: size) <= maxWidth + 0.5
                    }
                }
                // Use the layout with fewer lines whenever its text fits the current width.
                let candidates = [start.lines, target.lines].sorted { $0.count < $1.count }
                if let lines = candidates.first(where: fits) {
                    p.lines = lines
                } else {
                    p.lines = atlas.wrapLines(text: m.text, role: .regular, sizePt: size,
                                              maxWidthPt: maxWidth).map(\.text)
                }
            }
            return p
        }
        bubbleResize = resize
        return result
    }
}
