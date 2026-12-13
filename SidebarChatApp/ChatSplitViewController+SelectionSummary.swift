import UIKit
import UIKitCorePrivate

/// Selecting multiple conversations temporarily replaces the detail pane and search toolbar.
/// Keep them installed until the slide ends, unless a new conversation interrupts dismissal.
extension ChatSplitViewController {
    struct SelectionSummary {
        fileprivate var controller: ConversationSelectionViewController?
        fileprivate var transitionID: UUID?
        fileprivate var toolbar: SelectionToolbarTransition?
        fileprivate var searchCenterOffset: CGFloat = 0

        var isTransitioning: Bool { transitionID != nil }
    }

    var hasSelectionSummary: Bool { selectionSummary.controller != nil }
    var activeDetailView: UIView { selectionSummary.controller?.view ?? detail.view }

    func observeSelectionMode() {
        list.onSelectionModeChange = { [weak self] count, updateList in
            self?.updateSelectionSummary(count, updateList: updateList)
        }
        list.onSelectionCountChange = { [weak self] count in
            self?.selectionSummary.controller?.showCount(count)
        }
    }

    func interruptSummaryDismissal() {
        guard !hasSelectionSummary, selectionSummary.isTransitioning else { return }
        selectionSummary.transitionID = nil
        finishSelectionToolbarTransition()
        split.setViewController(detailNavigation, for: .secondary)
    }

    private func prepareSelectionSummary(count: Int) -> ConversationSelectionViewController {
        titleAligner.stop()
        if showsContact { hideContact() }
        detailNavigation.popToRootViewController(animated: false)
        let secondary = split.viewController(for: .secondary)
        let installed = (secondary as? UINavigationController)?.topViewController ?? secondary
        let summary = installed as? ConversationSelectionViewController ?? ConversationSelectionViewController()
        summary.showCount(count)
        if installed !== summary {
            // Size the live summary in the offscreen column before bringing it into view.
            split.setViewController(summary, for: .secondary)
            if !selection.isSelected { view.layoutIfNeeded() }
        }
        return summary
    }

    private func updateSelectionSummary(_ count: Int?, updateList: @escaping (Bool) -> Void) {
        let summary = count.map(prepareSelectionSummary)
        let animateList = view.window != nil && !UIAccessibility.isReduceMotionEnabled
        let animate = !selection.isSelected && animateList
        let hidesSidebar = summary != nil && hidesSidebarForDetail
        let update = {
            self.selectionSummary.controller = summary
            self.dividerHandle.attachDetailHalf(to: summary?.view ?? self.detailNavigation.view)
            if summary != nil {
                self.navigationItem.setRightBarButton(nil, animated: false)
                if hidesSidebar { self.splitSidebar?.isHidden = true }
                self.separator.isHidden = false
            } else {
                if !animate { self.split.setViewController(self.detailNavigation, for: .secondary) }
                self.navigationItem.setRightBarButton(
                    self.selection.isSelected ? self.expansionItem : nil,
                    animated: false
                )
            }
            if !animate { self.separator.isHidden = !self.showsDetailColumn }
            self.updateColumnGeometry()
        }
        guard animate else {
            selectionSummary.transitionID = nil
            finishSelectionToolbarTransition()
            if animateList {
                animatePaneResize({ updateList(true) }) { _ in }
            } else {
                updateList(true)
            }
            update()
            return
        }
        let startingFromList = summary != nil && selectionSummary.transitionID == nil
        let transition = UUID()
        selectionSummary.transitionID = transition
        if startingFromList {
            // Staging the wider column moves UIKit’s glass. Measure it first, relative
            // to the list so closing the sidebar does not change the destination.
            selectionSummary.searchCenterOffset = view.window.flatMap { floatingSearchControl(in: $0) }.map {
                $0.convert($0.bounds, to: list.view).midX - list.view.bounds.midX
            } ?? 0
            // Stage the line at the window edge, behind the vertical toolbar. The list's
            // content and its controls still end at the same safe-area edge.
            updateColumnGeometry()
            view.layoutIfNeeded()
            separator.isHidden = false
        }
        prepareSelectionToolbarTransition()
        // Entry uses the visible position. Done restores a new native toolbar
        // without the previous sidebar alignment transform.
        if startingFromList {
            selectionSummary.searchCenterOffset -= searchBarAligner.appliedOffset
        }
        animatePaneResize(withSidebar: hidesSidebar) {
            update()
            updateList(self.selectionSummary.toolbar == nil)
            self.view.layoutIfNeeded()
            self.selectionSummary.toolbar?.layout(
                in: self.list.view,
                showingTrash: summary != nil,
                query: self.list.search.text,
                searchOffset: self.sidebarTransition == nil
                    ? self.selectionSummary.searchCenterOffset
                    : 0,
                trashEnabled: (summary?.count ?? 0) > 0
            )
        } completion: { [weak self] _ in
            guard let self, selectionSummary.transitionID == transition else { return }
            selectionSummary.transitionID = nil
            // Leave the summary mounted while it moves away. Replacing it earlier makes UIKit
            // rebuild the split while the list is changing width.
            if !hasSelectionSummary { split.setViewController(detailNavigation, for: .secondary) }
            separator.isHidden = !showsDetailColumn
            updateColumnGeometry()
            view.layoutIfNeeded()
            finishSelectionToolbarTransition()
            updateScrollIndicator()
        }
    }

    func prepareSelectionToolbarTransition() {
        guard list.usesSelectionToolbar, selectionSummary.toolbar == nil,
              let navigation = listColumn.navigationController else { return }
        let transition = SelectionToolbarTransition(
            toolbar: navigation.toolbar,
            container: navigation.view
        )
        transition.layout(
            in: list.view,
            showingTrash: hasSelectionSummary,
            query: list.search.text,
            searchOffset: selectionSummary.searchCenterOffset,
            trashEnabled: (selectionSummary.controller?.count ?? 0) > 0
        )
        selectionSummary.toolbar = transition
        list.suspendSelectionToolbar()
    }

    func finishSelectionToolbarTransition() {
        guard let toolbarTransition = selectionSummary.toolbar else { return }
        list.updateSelectionToolbar(animated: false)
        listColumn.navigationController?.view.layoutIfNeeded()
        toolbarTransition.finish()
        selectionSummary.toolbar = nil
    }
}
