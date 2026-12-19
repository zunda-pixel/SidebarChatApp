import UIKit

/// The contact inspector beside the conversation. Opening it from an expanded conversation slides
/// the inspector in from past the trailing edge, so the conversation narrows only from that edge.
extension ChatSplitViewController {
    // Use the window, since a tiled sidebar also changes the split's own width.
    var isLandscapePad: Bool {
        guard traitCollection.userInterfaceIdiom == .pad, let window = view.window else { return false }
        return window.bounds.width > window.bounds.height
    }

    func updateContactListVisibility() {
        guard traitCollection.userInterfaceIdiom == .pad, contactOrigin?.wasExpanded == false else { return }
        if isLandscapePad {
            if !split.isShowing(.primary) { split.show(.primary) }
        } else if split.isShowing(.primary) {
            split.hide(.primary)
        }
    }

    /// The contact inspector's content. UIKit keeps its column inside the visible area as the split
    /// widens, so the slide moves the content instead.
    private var contactInspectorColumn: UIView? {
        split.viewController(for: .inspector)?.view
    }
    private var contactInspectorWidth: CGFloat {
        contactInspectorColumn?.superview?.frame.width ?? 0
    }

    /// Has UIKit size the inspector for the split's current width. UIKit sizes the inspector relative
    /// to the split and otherwise keeps that width until one of its width settings changes.
    private func resizeContactInspector() {
        split.preferredInspectorColumnWidth = contactInspectorWidth + 1
        split.preferredInspectorColumnWidth = UISplitViewController.automaticDimension
    }

    /// Widens the split past the trailing edge until the gain equals the width UIKit gives the
    /// inspector, which places the inspector just off screen, and returns that offset.
    private func moveContactInspectorOffscreen() -> CGFloat {
        var offset = contactInspectorWidth
        for _ in 0..<8 {
            contactInspectorOffset = offset
            updateColumnGeometry()
            resizeContactInspector()
            view.layoutIfNeeded()
            if abs(contactInspectorWidth - offset) < 0.5 { break }
            offset = contactInspectorWidth
        }
        return offset
    }

    /// Shows the contact beside the conversation, as Messages does with its inspector column.
    func showContact(named name: String) {
        guard !showsContact else { return }
        let contact = ContactDetailViewController(name: name) { [weak self] in
            self?.hideContact()
        }
        let hidesSidebar = traitCollection.userInterfaceIdiom == .pad && splitSidebar?.isHidden == false
        contactOrigin = ContactOrigin(wasExpanded: detailIsExpanded, restoreSidebar: hidesSidebar)
        if hidesSidebar { splitSidebar?.isHidden = true }
        updateContactListVisibility()
        expansionHost.setRightBarButton(nil, animated: false)
        navigationController?.setNeedsUpdateOfVerticalBarConfiguration()
        searchBarAligner.list = list.view
        searchBarAligner.start(contact: true)
        split.setViewController(
            UINavigationController(rootViewController: contact),
            for: .inspector
        )
        // Keep the conversation list offscreen as the iPad sidebar slides. Switching
        // to a hidden primary mid-resize clips the conversation at its old offset.
        let keepsExpansion = detailIsExpanded && isLandscapePad
        guard detailIsExpanded, hingePosition == nil, !keepsExpansion else {
            if !keepsExpansion { setDetailExpanded(false) }
            startTitleAlignment(followingPane: true)
            let previousTrailingEdge = messages.trailingEdge
            split.show(.inspector)
            updateMessagesTrailingInset()
            view.layoutIfNeeded()
            messages.animateTrailingEdge(from: previousTrailingEdge)
            return
        }
        // Swap the expansion's leading offset for a hidden list, then show the inspector past the
        // trailing edge so the conversation keeps its width. Both steps look identical to the expanded
        // conversation, and UIKit would animate them as sliding columns, so a zero duration settles
        // them. Bringing the split's trailing edge back then slides the inspector in while the
        // conversation narrows from its trailing edge.
        titleAligner.stop()
        let transition = beginDetailResize()
        UIView.animate(withDuration: 0) {
            self.split.hide(.primary)
            self.setDetailExpanded(false)
            self.split.show(.inspector)
            self.updateColumnGeometry()
            self.view.layoutIfNeeded()
            _ = self.moveContactInspectorOffscreen()
            self.setContactToolbarMargin(true)
            self.view.layoutIfNeeded()
        }
        startTitleAlignment(followingPane: true)
        animateContactInspector(
            transition,
            offset: 0,
            toolbarMargin: false,
            paneWidth: columnLayout.splitDetailWidth
        )
    }

    /// Keeps the conversation clear of the vertical toolbar's safe area, which the inspector takes
    /// from it, so the conversation does not widen as the contact starts or finishes sliding.
    private func setContactToolbarMargin(_ visible: Bool) {
        let inset = visible ? view.safeAreaInsets.right : 0
        if detailNavigation.additionalSafeAreaInsets.right != inset {
            detailNavigation.additionalSafeAreaInsets.right = inset
        }
        updateMessagesTrailingInset()
    }

    /// Outgoing bubbles reach the vertical toolbar's safe area, which already separates them from
    /// the screen edge. Beside the contact, they keep the leading margin instead, as in Messages.
    func updateMessagesTrailingInset() {
        // Native inspector layout can run before isShowing reflects its requested state.
        // The manual expanded transition swaps columns itself and needs their actual state.
        let inspectorShown = detailSizeTransition == nil
            ? showsContact
            : split.isShowing(.inspector)
        let contactBesideMessages = inspectorShown
            && detailNavigation.additionalSafeAreaInsets.right == 0
        messages.setVerticalToolbarVisible(
            view.safeAreaInsets.right > 0
                && tabBarController?.sidebar.isAvailable == true
                && !contactBesideMessages
        )
    }

    /// Slides the contact inspector, which stays at the split's trailing edge, by moving that edge,
    /// so the conversation narrows or widens as the contact enters or leaves.
    private func animateContactInspector(
        _ transition: UUID,
        offset: CGFloat,
        toolbarMargin: Bool,
        paneWidth: CGFloat,
        completion: (() -> Void)? = nil
    ) {
        animatePaneResize {
            self.contactInspectorOffset = offset
            self.updateColumnGeometry()
            self.resizeContactInspector()
            self.setContactToolbarMargin(toolbarMargin)
            self.messages.resizeBubbles(toPaneWidth: paneWidth)
            self.view.layoutIfNeeded()
        } completion: { [weak self] _ in
            guard let self, detailSizeTransition == transition else { return }
            completion?()
            finishDetailResize()
        }
    }

    func hideContact() {
        guard let origin = contactOrigin else { return }
        searchBarAligner.start(contact: true)
        let restoresExpansion = origin.wasExpanded && selection.isSelected
        contactOrigin = nil
        if origin.restoreSidebar, selection.isSelected, isLandscapePad, conversationSidebarLayout == .tile {
            splitSidebar?.isHidden = false
        }
        if restoresExpansion && !detailIsExpanded && hingePosition == nil {
            // The reverse: push the split's trailing edge out until the inspector is off screen so the contact
            // slides away while the conversation widens, then return to the expanded layout, which
            // looks identical, without animating it.
            titleAligner.stop()
            let transition = beginDetailResize()
            var offscreen: CGFloat = 0
            UIView.animate(withDuration: 0) {
                offscreen = self.moveContactInspectorOffscreen()
                self.contactInspectorOffset = 0
                self.updateColumnGeometry()
                self.resizeContactInspector()
                self.view.layoutIfNeeded()
            }
            startTitleAlignment(followingPane: true)
            animateContactInspector(
                transition,
                offset: offscreen,
                toolbarMargin: true,
                paneWidth: columnLayout.expandedDetailWidth
            ) {
                UIView.animate(withDuration: 0) {
                    self.setContactToolbarMargin(false)
                    self.split.hide(.inspector)
                    self.split.show(.primary)
                    self.contactInspectorOffset = 0
                    self.setDetailExpanded(true)
                    self.separator.isHidden = true
                    self.view.layoutIfNeeded()
                }
            }
        } else {
            startTitleAlignment(followingPane: true)
            let previousTrailingEdge = messages.trailingEdge
            split.hide(.inspector)
            updateMessagesTrailingInset()
            if restoresExpansion {
                setDetailExpanded(true)
            }
            updatePrimaryColumnVisibility()
            view.layoutIfNeeded()
            messages.animateTrailingEdge(from: previousTrailingEdge)
        }
        if isConversationOnTop {
            showExpansionButton()
        }
    }
}
