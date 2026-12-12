import AnimationTesting
import UIKit

/// The tiled sidebar: opening it clears the conversation, and selecting a row while it moves
/// reverses it toward the newly selected conversation.
extension ChatSplitViewController {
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
        if sidebar.isHidden, selection.detailID != nil {
            messages.view.layoutIfNeeded()
            messagesMinimumWidth.constant = messages.view.bounds.width
            messagesMinimumWidth.isActive = true
        }
        // Mount the glass over trash before the sidebar animator captures its starting frame.
        if !sidebar.isHidden, hasSelectionSummary, !UIAccessibility.isReduceMotionEnabled {
            prepareSelectionToolbarTransition()
        }
        animator.addAnimations { [weak self] in
            guard let self, sidebarTransition == transition else { return }
            if sidebar.isHidden {
                showPendingConversation()
            } else if sidebar.preferredLayout == .tile || hasSelectionSummary {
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
                sidebar.preferredLayout = selection.isSelected ? .overlap : .tile
            }
            if !selection.isSelected {
                clearDetailContent()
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
