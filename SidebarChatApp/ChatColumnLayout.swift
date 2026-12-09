import CoreGraphics

/// The Chat split's column sizes for the current window, hinge and selection.
///
/// Only values are computed here. `ChatSplitViewController.updateColumnGeometry()` applies them to
/// UIKit in a fixed order, because each split width setter lays out synchronously.
struct ChatColumnLayout {
    /// The window's width.
    var fullWidth: CGFloat
    /// The Duo hinge's midpoint when it divides the window vertically.
    var hingePosition: CGFloat?
    /// The trailing safe-area inset that the vertical toolbar reserves.
    var toolbarInset: CGFloat
    /// The width of the split controller's own view.
    var boundsWidth: CGFloat
    /// Whether the detail column is on screen: a conversation or the multiple selection summary.
    var showsDetailColumn: Bool
    /// Whether the detail still holds a conversation, including while it leaves the screen.
    var hasDetailConversation: Bool
    /// How far the split extends past the trailing edge for a sliding contact inspector.
    var contactInspectorOffset: CGFloat

    private static let listFraction: CGFloat = 0.42
    private static let sidebarWidth: CGFloat = 280

    /// The list column's width beside a conversation. On the folded Duo, the list ends at the hinge.
    var listWidth: CGFloat { hingePosition ?? fullWidth * Self.listFraction }

    var splitDetailWidth: CGFloat { max(0, fullWidth - listWidth - toolbarInset) }

    var expandedDetailWidth: CGFloat { fullWidth - toolbarInset }

    /// Keeps the offscreen detail at its settled width. In folded split view, UIKit fits the
    /// columns into the two reserved display regions.
    var minimumSecondaryWidth: CGFloat {
        hingePosition == nil || !showsDetailColumn ? splitDetailWidth : 0
    }

    /// While the full-width list hides a leaving conversation, the list reaches past the vertical
    /// toolbar by this much so the detail exits behind it.
    var outgoingInset: CGFloat { !showsDetailColumn && hasDetailConversation ? toolbarInset : 0 }

    var splitTrailing: CGFloat { showsDetailColumn ? contactInspectorOffset : splitDetailWidth + outgoingInset }

    var preferredPrimaryWidth: CGFloat {
        showsDetailColumn ? listWidth : max(0, boundsWidth - toolbarInset + outgoingInset)
    }

    var minimumPrimaryWidth: CGFloat {
        showsDetailColumn ? min(Self.sidebarWidth, listWidth) : preferredPrimaryWidth
    }

    /// The list's trailing constraint inside its column.
    var listTrailing: CGFloat { -outgoingInset }
}
