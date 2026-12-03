// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

#if canImport(UIKit)
import Testing
import UIKit
@testable import BakingRecipeUIFoundation

/// `extendRowsBeneathTrailingBar`: on the iPhone Duo a vertical bar at the trailing edge insets the
/// safe area for the whole height. Here an additional safe area inset that the window doesn't have
/// stands in for that bar.
@MainActor
@Suite("Rows beneath a trailing bar")
struct TrailingBarTests {

    /// a table view controller shown in a window, with `trailingBar` points of the safe area taken by a bar
    private func showTable(trailingBar: CGFloat) -> (UITableViewController, UIWindow) {
        let controller = UITableViewController(style: .insetGrouped)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        window.rootViewController = controller
        window.isHidden = false
        controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: trailingBar)
        window.layoutIfNeeded()
        controller.extendRowsBeneathTrailingBar()
        return (controller, window)
    }

    @Test("With a trailing bar the rows get the same margin on both sides")
    func symmetricMargins() {
        let (controller, window) = showTable(trailingBar: 80)
        defer { window.isHidden = true }
        let tableView = controller.tableView!

        #expect(controller.view.safeAreaInsets.right == 80)
        #expect(tableView.insetsLayoutMarginsFromSafeArea == false)
        #expect(tableView.insetsContentViewsToSafeArea == false)
        let margin = controller.systemMinimumLayoutMargins.leading
        #expect(tableView.directionalLayoutMargins.trailing == margin)
        #expect(tableView.directionalLayoutMargins.leading == margin)
    }

    @Test("Without a bar UIKit's own margins stay")
    func noBar() {
        let (controller, window) = showTable(trailingBar: 0)
        defer { window.isHidden = true }

        #expect(controller.tableView.insetsLayoutMarginsFromSafeArea)
        #expect(controller.tableView.insetsContentViewsToSafeArea)
        #expect(controller.viewRespectsSystemMinimumLayoutMargins)
    }

    @Test("When the bar goes away, e.g. after folding, UIKit's margins come back")
    func barGoesAway() {
        let (controller, window) = showTable(trailingBar: 80)
        defer { window.isHidden = true }

        controller.additionalSafeAreaInsets = .zero
        window.layoutIfNeeded()
        controller.extendRowsBeneathTrailingBar()

        #expect(controller.tableView.insetsLayoutMarginsFromSafeArea)
        #expect(controller.tableView.insetsContentViewsToSafeArea)
        #expect(controller.viewRespectsSystemMinimumLayoutMargins)
    }
}
#endif
