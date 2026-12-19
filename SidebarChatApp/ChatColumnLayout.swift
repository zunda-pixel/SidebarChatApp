import Foundation

/// Keep the app’s saved width in step with UIKit’s own divider preference.
struct SavedListWidth {
    private static let fractionKey = "ChatListWidthFraction"
    private static let pinKey = "ChatInterruptedDividerDrag"

    private(set) var fraction: CGFloat
    var isPinned = UserDefaults.standard.bool(forKey: pinKey) {
        didSet {
            if isPinned != oldValue { UserDefaults.standard.set(isPinned, forKey: Self.pinKey) }
        }
    }

    init() {
        let stored = UserDefaults.standard.double(forKey: Self.fractionKey)
        fraction = stored > 0 ? stored : ChatColumnLayout.defaultListFraction
    }

    mutating func remember(_ width: CGFloat, fullWidth: CGFloat) {
        let newFraction = width / fullWidth
        guard fraction != newFraction else { return }
        fraction = newFraction
        UserDefaults.standard.set(Double(fraction), forKey: Self.fractionKey)
    }
}


/// The Chat split's column sizes for the current window, hinge and selection.
///
/// Only values are computed here. `ChatSplitViewController.updateColumnGeometry()` applies them to
/// UIKit in a fixed order, because each split width setter lays out synchronously.
struct ChatColumnLayout {
    /// Chat's available width after accounting for a persistent tiled sidebar.
    var fullWidth: CGFloat
    /// The Duo hinge's midpoint when it divides the window vertically.
    var hingePosition: CGFloat?
    /// The trailing safe-area inset that the vertical toolbar reserves.
    var toolbarInset: CGFloat
    /// The width of the split controller's own view.
    var boundsWidth: CGFloat
    /// Whether the detail column is on screen: a conversation or the multiple selection summary.
    var showsDetailColumn: Bool
    /// Extra space beyond the toolbar for the departing divider, or nil at rest.
    var offscreenDividerWidth: CGFloat?
    /// The selection count adapts to the width UIKit gives the secondary column.
    var hasSelectionSummary: Bool
    /// How far the split extends past the trailing edge for a sliding contact inspector.
    var contactInspectorOffset: CGFloat
    /// The list column's share of the available width beside a conversation, which dragging the divider changes.
    var listFraction: CGFloat = Self.defaultListFraction
    /// Whether the settled split lets the person drag the divider. UIKit then resizes the columns
    /// within `minimumListWidth...maximumListWidth`.
    var allowsListResize = false
    var draggedWidth: CGFloat?
    var keepsDividerWidth = false

    static let defaultListFraction: CGFloat = 0.42
    /// The native sidebar's width, which is also the narrowest list beside a conversation.
    static let minimumListWidth: CGFloat = 280
    static let minimumInspectorWidth: CGFloat = 320

    // Initial drag response and asymptotic travel beyond either divider limit.
    private static let overscrollResponse: CGFloat = 0.55
    private static let overscrollLimit: CGFloat = 320

    /// The widest list beside a conversation: half the available width, leaving the other half to the detail
    /// and the vertical toolbar.
    var maximumListWidth: CGFloat { max(Self.minimumListWidth, fullWidth / 2) }

    func limitedListWidth(_ width: CGFloat) -> CGFloat {
        min(max(width, Self.minimumListWidth), maximumListWidth)
    }

    func resistedListWidth(_ width: CGFloat, startingAt start: CGFloat) -> CGFloat {
        let lower = min(start, Self.minimumListWidth)
        let upper = max(start, maximumListWidth)
        let anchor = min(max(width, lower), upper)
        let distance = (width - anchor) * Self.overscrollResponse
        return anchor + distance / (1 + abs(distance) / Self.overscrollLimit)
    }

    /// The list column's width beside a conversation. On the folded Duo, the list ends at the hinge.
    var listWidth: CGFloat {
        hingePosition ?? draggedWidth ?? limitedListWidth(fullWidth * listFraction)
    }

    var splitDetailWidth: CGFloat { max(0, fullWidth - listWidth - toolbarInset) }

    var expandedDetailWidth: CGFloat { fullWidth - toolbarInset }

    private var pinsListWidth: Bool { draggedWidth != nil || keepsDividerWidth }

    /// Reserve room for the widest list. Requiring both panes to fit exactly
    /// can make UIKit collapse the list when the divider is at its minimum.
    var minimumSecondaryWidth: CGFloat {
        if pinsListWidth || hasSelectionSummary || (hingePosition != nil && showsDetailColumn) {
            return 0
        }
        return max(0, fullWidth - maximumListWidth - toolbarInset)
    }

    var maximumPrimaryWidth: CGFloat {
        if pinsListWidth { return listWidth }
        return allowsListResize ? maximumListWidth : .greatestFiniteMagnitude
    }

    /// While the full-width list hides a leaving conversation, the list reaches past the vertical
    /// toolbar by this much so the detail exits behind it.
    var outgoingInset: CGFloat {
        guard !showsDetailColumn, let offscreenDividerWidth else { return 0 }
        return toolbarInset + offscreenDividerWidth
    }

    var splitTrailing: CGFloat {
        showsDetailColumn ? contactInspectorOffset : splitDetailWidth + outgoingInset
    }

    // UIKit can restore a dragged width instead of the preferred width.
    // Fill the list-only window even when that saved width is narrower.
    var minimumPrimaryWidth: CGFloat {
        if pinsListWidth { return listWidth }
        return showsDetailColumn ? min(
            Self.minimumListWidth,
            listWidth
        ) : max(0, boundsWidth - toolbarInset + outgoingInset)
    }

    /// The list's trailing constraint inside its column.
    var listTrailing: CGFloat { -outgoingInset }
}
