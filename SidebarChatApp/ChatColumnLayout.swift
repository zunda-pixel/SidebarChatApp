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
    /// Whether the detail has content moving to or from the edge behind the toolbar.
    var keepsDetailOffscreen: Bool
    /// The selection count adapts to the width UIKit gives the secondary column.
    var hasSelectionSummary: Bool
    /// A tiled sidebar and the selection summary share the window with the list.
    var fitsSummaryBesideSidebar: Bool
    /// How far the split extends past the trailing edge for a sliding contact inspector.
    var contactInspectorOffset: CGFloat
    /// The list column's share of the window beside a conversation, which dragging the divider changes.
    var listFraction: CGFloat = Self.defaultListFraction
    /// Whether the settled split lets the person drag the divider. UIKit then resizes the columns
    /// within `minimumListWidth...maximumListWidth`.
    var allowsListResize = false

    static let defaultListFraction: CGFloat = 0.42
    /// The native sidebar's width, which is also the narrowest list beside a conversation.
    static let minimumListWidth: CGFloat = 280

    /// The widest list beside a conversation: half the window, leaving the other half to the detail
    /// and the vertical toolbar.
    var maximumListWidth: CGFloat { max(Self.minimumListWidth, fullWidth / 2) }

    /// The list column's width beside a conversation. On the folded Duo, the list ends at the hinge.
    var listWidth: CGFloat {
        let preferredWidth = min(max(fullWidth * listFraction, Self.minimumListWidth), maximumListWidth)
        if fitsSummaryBesideSidebar {
            return min(preferredWidth, max(Self.minimumListWidth, (boundsWidth - toolbarInset) / 2))
        }
        return hingePosition ?? preferredWidth
    }

    var splitDetailWidth: CGFloat { max(0, fullWidth - listWidth - toolbarInset) }

    var expandedDetailWidth: CGFloat { fullWidth - toolbarInset }

    /// Keeps the offscreen detail at its settled width. In folded split view, UIKit fits the
    /// columns into the two reserved display regions. While the divider can be dragged, the detail
    /// only has to keep the width that the widest list leaves.
    var minimumSecondaryWidth: CGFloat {
        if allowsListResize { return max(0, fullWidth - maximumListWidth - toolbarInset) }
        if hasSelectionSummary { return 0 }
        return hingePosition == nil || !showsDetailColumn ? splitDetailWidth : 0
    }

    var maximumPrimaryWidth: CGFloat {
        allowsListResize ? maximumListWidth : .greatestFiniteMagnitude
    }

    /// While the full-width list hides a leaving conversation, the list reaches past the vertical
    /// toolbar by this much so the detail exits behind it.
    var outgoingInset: CGFloat { !showsDetailColumn && keepsDetailOffscreen ? toolbarInset : 0 }

    var splitTrailing: CGFloat { showsDetailColumn ? contactInspectorOffset : splitDetailWidth + outgoingInset }

    var preferredPrimaryWidth: CGFloat {
        showsDetailColumn ? listWidth : max(0, boundsWidth - toolbarInset + outgoingInset)
    }

    var minimumPrimaryWidth: CGFloat {
        // The preferred width fills the unselected window. Keep the smaller limit
        // in place so UIKit does not lay out the split twice when a conversation opens.
        min(Self.minimumListWidth, preferredPrimaryWidth)
    }

    /// The list's trailing constraint inside its column.
    var listTrailing: CGFloat { -outgoingInset }
}
