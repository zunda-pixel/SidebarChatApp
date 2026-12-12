import UIKit

/// The flipped message list layout. It keeps a pinned edge in place while the pane resizes,
/// starts newly visible rows at their pre-resize attributes and places a sent bubble over the composer.
final class ChatMessageLayout: UICollectionViewFlowLayout {
    enum PinnedEdge { case latest, oldest }

    var pinnedEdge: PinnedEdge?
    private var resizeStartAttributes: [IndexPath: UICollectionViewLayoutAttributes] = [:]

    func clearResize() {
        pinnedEdge = nil
        resizeStartAttributes.removeAll()
    }

    /// Newly visible rows also need their starting frames. For a reversal use
    /// the position currently on screen wherever a live cell exists.
    func pinOldestMessage(rowCount: Int) {
        pinnedEdge = .oldest
        resizeStartAttributes = Dictionary(uniqueKeysWithValues: (0..<rowCount).compactMap { item in
            let row = IndexPath(item: item, section: 0)
            guard let attributes = layoutAttributesForItem(at: row)?.copy()
                as? UICollectionViewLayoutAttributes else { return nil }
            if let frame = collectionView?.cellForItem(at: row)?.layer.presentation()?.frame {
                attributes.frame = frame
            }
            return (row, attributes)
        })
    }

    override func targetContentOffset(
        forProposedContentOffset proposedContentOffset: CGPoint
    ) -> CGPoint {
        guard let pinnedEdge, let collectionView else {
            return super.targetContentOffset(forProposedContentOffset: proposedContentOffset)
        }
        let inset = collectionView.adjustedContentInset
        let y: CGFloat
        switch pinnedEdge {
        case .latest:
            y = -inset.top
        case .oldest:
            y = max(
                -inset.top,
                collectionViewContentSize.height - collectionView.bounds.height + inset.bottom
            )
        }
        return CGPoint(x: proposedContentOffset.x, y: y)
    }

    var sendSourceFrame: CGRect?
    var sendBubbleFrame: CGRect = .zero

    override func initialLayoutAttributesForAppearingItem(
        at itemIndexPath: IndexPath
    ) -> UICollectionViewLayoutAttributes? {
        // Recycled cells enter at their final row, rather than animating from the
        // cached position of a different message when a conversation is reopened.
        if let start = resizeStartAttributes[itemIndexPath] {
            return start.copy() as? UICollectionViewLayoutAttributes
        }
        guard let attributes = layoutAttributesForItem(at: itemIndexPath)?.copy()
            as? UICollectionViewLayoutAttributes else { return nil }
        if itemIndexPath.item == 0, let sendSourceFrame, let collectionView {
            let source = collectionView.convert(sendSourceFrame, from: collectionView.window)
            let scale: CGFloat = 1.15
            let bubbleOffset = sendBubbleFrame.midX - attributes.size.width / 2
            attributes.center = CGPoint(
                x: source.minX + 2 + sendBubbleFrame.width * scale / 2 - bubbleOffset * scale,
                y: source.midY
            )
            attributes.transform = CGAffineTransform(scaleX: scale, y: scale)
            attributes.alpha = 1
        }
        return attributes
    }

    override func finalizeCollectionViewUpdates() {
        super.finalizeCollectionViewUpdates()
        sendSourceFrame = nil
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
            || super.shouldInvalidateLayout(forBoundsChange: newBounds)
    }

    override func invalidationContext(
        forBoundsChange newBounds: CGRect
    ) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forBoundsChange: newBounds)
        if newBounds.width != collectionView?.bounds.width {
            (context as? UICollectionViewFlowLayoutInvalidationContext)?.invalidateFlowLayoutDelegateMetrics = true
        }
        return context
    }
}
