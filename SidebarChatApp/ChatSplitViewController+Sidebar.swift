import AnimationTesting
import UIKit

/// The tiled sidebar can stay beside both Chat columns on a wide iPad.
extension ChatSplitViewController {
    // A manual reopen in portrait tiles the sidebar even when selecting a row
    // would automatically close it to give the conversation more room.
    var conversationSidebarLayout: UITabBarController.Sidebar.Layout {
        if traitCollection.userInterfaceIdiom == .pad,
           let window = viewIfLoaded?.window ?? tabBarController?.viewIfLoaded?.window,
           window.bounds.width <= window.bounds.height { return .tile }
        return hasRoomForSidebarOnSelection ? .tile : .overlap
    }

    /// While hidden, reserve the native sidebar minimum. When tiled, use its actual width.
    /// A half-width list should leave at least 400 pt for the conversation.
    var hasRoomForSidebarOnSelection: Bool {
        // When returning from Home, Chat isn't attached yet. Use the tab
        // controller's window until the live column width is available.
        let content = viewIfLoaded
        guard traitCollection.userInterfaceIdiom == .pad,
              let window = content?.window ?? tabBarController?.viewIfLoaded?.window else { return false }
        let maximumWidth = window.bounds.width - ChatColumnLayout.minimumListWidth
        let availableWidth = min(content?.bounds.width ?? maximumWidth, maximumWidth)
        return availableWidth >= 800
    }

    var hidesSidebarForDetail: Bool {
        guard let sidebar = splitSidebar, !sidebar.isHidden else { return false }
        return sidebar.preferredLayout != .tile || !hasRoomForSidebarOnSelection
    }

    // Home can open the sidebar while Chat is offscreen. During multiple selection
    // the conversation is also retained behind the count until Done. Only a tiled
    // sidebar reduces Chat's width; an edge overlay leaves the conversation intact.
    func clearRetainedConversationIfTiledInPortrait() {
        guard selection.isSelected, traitCollection.userInterfaceIdiom == .pad,
              let window = viewIfLoaded?.window, window.bounds.width <= window.bounds.height,
              let sidebar = splitSidebar, !sidebar.isHidden, sidebar.preferredLayout == .tile,
              view.bounds.width < window.bounds.width else { return }
        if showsContact { hideContact() }
        closeConversationImmediately()
    }

    func adaptSidebarAfterResize() {
        guard traitCollection.userInterfaceIdiom == .pad, showsDetailColumn,
              sidebarTransition == nil, let sidebar = splitSidebar else { return }
        if sidebar.isHidden {
            sidebar.preferredLayout = conversationSidebarLayout
        } else if sidebar.preferredLayout == .tile, conversationSidebarLayout != .tile {
            sidebar.isHidden = true
        }
    }

    func conversationRowDuringSidebarTransition(
        at point: CGPoint,
        in window: UIWindow
    ) -> IndexPath? {
        guard sidebarTransition != nil,
              let sidebar = tabBarController?.sidebar,
              sidebar.preferredLayout == .tile else { return nil }

        // The controller's view wraps the collection view. Convert into the collection view,
        // whose bounds origin carries the scroll offset.
        let listLayer = list.collectionView.layer.presentation() ?? list.collectionView.layer
        let windowLayer = window.layer.presentation() ?? window.layer
        let location = listLayer.convert(point, from: windowLayer)
        guard listLayer.bounds.contains(location),
              let row = list.collectionView.indexPathForItem(at: location),
              !sidebar.isHidden || row == list.selectedRow else { return nil }
        return row
    }

    func sidebarVisibilityWillChange(
        _ sidebar: UITabBarController.Sidebar,
        animator: any UITabBarController.Sidebar.Animating
    ) {
        // A manual reopen takes precedence over the pre-inspector sidebar state.
        if !sidebar.isHidden { contactOrigin?.restoreSidebar = false }
        searchBarAligner.list = list.view
        searchBarAligner.start()
        let transition = UUID()
        sidebarTransition = transition
        let interval = AppInstrumentation.shared.begin(
            ChatEvent.sidebar.signpost,
            animation: true,
            input: ["opening": "\(!sidebar.isHidden)"]
        )
        updateScrollIndicator()
        // While the sidebar hides, UIKit can briefly apply a wider leading safe-area inset to the
        // detail. Keep the messages at their settled width so the flipped list is not resized
        // inside the animation, which would shift its scroll position and edge effect.
        messagesMinimumWidth.isActive = false
        if sidebar.isHidden, selection.detailID != nil, conversationSidebarLayout == .overlap {
            messages.view.layoutIfNeeded()
            messagesMinimumWidth.constant = messages.view.bounds.width
            messagesMinimumWidth.isActive = true
        }
        // The list has already cleared its selected row on an explicit deselection.
        // Portrait uses the space beside the sidebar for the list alone.
        let keepsSelection = conversationSidebarLayout == .tile
            && (hasSelectionSummary || (isLandscapePad && list.selectedConversationID != nil))
        // Mount the glass over trash before the sidebar animator captures its starting frame.
        if !sidebar.isHidden, !keepsSelection, hasSelectionSummary, !UIAccessibility.isReduceMotionEnabled {
            prepareSelectionToolbarTransition()
        }
        animator.addAnimations { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            // Move both columns in UIKit's sidebar animation so the bubbles
            // track the conversation's trailing edge as the inspector leaves.
            if !sidebar.isHidden, isLandscapePad, showsContact {
                hideContact()
            }
            if sidebar.isHidden {
                showPendingConversation()
            } else if !keepsSelection, sidebar.preferredLayout == .tile || hasSelectionSummary {
                // Clear the retained conversation first so ending selection cannot restore it.
                clearConversationSelection()
                if hasSelectionSummary {
                    list.setSelectionModeEnabled(false)
                } else if selection.detailID != nil {
                    startTitleAlignment(outgoing: true)
                }
            }
            view.layoutIfNeeded()
            // Let the update link align the search field after UIKit commits these animations.
            // Inside this block the list and the field report geometry from different moments,
            // which moved the field away for one frame when the sidebar reversed.
            detailNavigation.layoutTitle()
        }
        animator.addCompletion { [weak self] in
            AppInstrumentation.shared.end(interval)
            guard let self, sidebarTransition == transition else { return }
            sidebarTransition = nil
            messagesMinimumWidth.isActive = false
            if sidebar.isHidden {
                showPendingConversation()
                sidebar.preferredLayout = selection.isSelected ? conversationSidebarLayout : .tile
            }
            if !selection.isSelected {
                clearDetailContent()
            } else if hasSelectionSummary {
                clearRetainedConversationIfTiledInPortrait()
            }
            view.layoutIfNeeded()
            titleAligner.stop()
            searchBarAligner.finish()
            updateNavigationTitles()
            updateScrollIndicator()
            // Closing the detail narrows the list column and moves UIKit's field without
            // animation. Correct it in this commit rather than in the next frame.
            searchBarAligner.tick()
        }
    }

    func showPendingConversation() {
        guard let id = selection.pendingID else { return }
        selection.pendingID = nil
        showConversation(id)
    }

    /// The sidebar, unless Chat uses bottom tabs.
    var splitSidebar: UITabBarController.Sidebar? {
        guard let sidebar = tabBarController?.sidebar,
              sidebar.preferredPlacement != .tabBar else { return nil }
        return sidebar
    }

    func closeConversation() {
        titleAligner.stop()
        selection.pendingID = nil
        // The opening sidebar clears the conversation as it moves.
        if !openTiledSidebar() {
            closeConversationImmediately()
        }
    }

    /// Returns whether a hidden sidebar started to open.
    @discardableResult
    func openTiledSidebar() -> Bool {
        guard let sidebar = splitSidebar, sidebar.isHidden else { return false }
        sidebar.preferredLayout = .tile
        sidebar.isHidden = false
        return true
    }
}
