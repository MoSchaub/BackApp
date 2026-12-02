// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import UIKit

public extension UITableViewController {

    /// Lets the rows use the space below a vertical bar at the trailing edge.
    ///
    /// On the iPhone Duo the navigation bar's buttons sit in a vertical bar at the trailing edge,
    /// and UIKit keeps the rows clear of it for the whole height, leaving an empty strip below the
    /// buttons. This gives the rows the same margin to the trailing edge as to the leading side;
    /// the bar's buttons float over the rows' trailing ends, like over content scrolling under a bar.
    ///
    /// Only the part of the trailing safe area inset that the window doesn't have is treated as the
    /// bar, so insets of the hardware (the Dynamic Island in landscape) stay. The leading side is
    /// left alone: there the split view's sidebar can float over the detail column.
    ///
    /// Call it from `viewDidLayoutSubviews()`; it only changes the margins when they differ.
    func extendRowsBeneathTrailingBar() {
        guard isViewLoaded, let window = view.window else { return }
        let rightToLeft = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let safeArea = view.safeAreaInsets
        let leadingSafeArea = rightToLeft ? safeArea.right : safeArea.left
        let trailingSafeArea = rightToLeft ? safeArea.left : safeArea.right

        // the window's own inset reaches into the view only where the view ends at the window's edge
        let frame = view.convert(view.bounds, to: window)
        let windowInset = rightToLeft ? window.safeAreaInsets.left : window.safeAreaInsets.right
        let distanceToWindowEdge = rightToLeft ? frame.minX - window.bounds.minX : window.bounds.maxX - frame.maxX
        let hardwareInset = max(0, windowInset - max(0, distanceToWindowEdge))
        let barInset = trailingSafeArea - hardwareInset

        let tableView = self.tableView!
        guard barInset > 1 else {
            // no bar (any more), e.g. after folding or rotating: back to UIKit's own margins
            if !tableView.insetsLayoutMarginsFromSafeArea {
                viewRespectsSystemMinimumLayoutMargins = true
                tableView.insetsLayoutMarginsFromSafeArea = true
                tableView.insetsContentViewsToSafeArea = true
            }
            return
        }

        let margin = systemMinimumLayoutMargins.leading
        var margins = tableView.directionalLayoutMargins
        margins.leading = leadingSafeArea + margin
        margins.trailing = hardwareInset + margin
        guard tableView.insetsLayoutMarginsFromSafeArea || tableView.directionalLayoutMargins != margins else { return }
        viewRespectsSystemMinimumLayoutMargins = false
        tableView.insetsLayoutMarginsFromSafeArea = false
        tableView.insetsContentViewsToSafeArea = false
        tableView.directionalLayoutMargins = margins
    }
}
