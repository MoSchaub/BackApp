// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import UIKit

/// Keeps the placeholder in the detail column of the recipe split view while no recipe is shown,
/// when the split view collapses (iPhone, folding the iPhone Duo, narrow iPad window) and expands again.
final class RecipeSplitViewDelegate: NSObject, UISplitViewControllerDelegate {

    /// whether the list shows a recipe in the detail column
    private let isShowingRecipe: () -> Bool

    /// called after the split view collapsed or expanded, e.g. to switch the list's navigation bar layout
    private let didCollapseOrExpand: () -> Void

    init(isShowingRecipe: @escaping () -> Bool, didCollapseOrExpand: @escaping () -> Void) {
        self.isShowingRecipe = isShowingRecipe
        self.didCollapseOrExpand = didCollapseOrExpand
    }

    /// The placeholder for the split view's detail column, wrapped in a navigation controller like the recipe detail
    static func makePlaceholder() -> UINavigationController {
        UINavigationController(rootViewController: RecipePlaceholderViewController())
    }

    static func isPlaceholder(_ viewController: UIViewController?) -> Bool {
        (viewController as? UINavigationController)?.viewControllers.first is RecipePlaceholderViewController
            || viewController is RecipePlaceholderViewController
    }

    // MARK: Column style (iOS 26+)

    // when collapsing, show the recipe list instead of the placeholder
    func splitViewController(_ svc: UISplitViewController,
                             topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column) -> UISplitViewController.Column {
        Self.isPlaceholder(svc.viewController(for: .secondary)) ? .primary : proposedTopColumn
    }

    // When expanding, the split view shows its old detail column again, which can be the recipe the user went back
    // from while collapsed, or one they deleted. Without a shown recipe, show the placeholder instead.
    func splitViewController(_ svc: UISplitViewController,
                             displayModeForExpandingToProposedDisplayMode proposedDisplayMode: UISplitViewController.DisplayMode) -> UISplitViewController.DisplayMode {
        if !isShowingRecipe(), !Self.isPlaceholder(svc.viewController(for: .secondary)) {
            svc.setViewController(Self.makePlaceholder(), for: .secondary)
        }
        return proposedDisplayMode
    }

    func splitViewControllerDidCollapse(_ svc: UISplitViewController) {
        didCollapseOrExpand()
    }

    func splitViewControllerDidExpand(_ svc: UISplitViewController) {
        didCollapseOrExpand()
    }

    // MARK: Classic style

    // drop the placeholder when collapsing instead of pushing it onto the list
    func splitViewController(_ splitViewController: UISplitViewController,
                             collapseSecondary secondaryViewController: UIViewController,
                             onto primaryViewController: UIViewController) -> Bool {
        Self.isPlaceholder(secondaryViewController)
    }

    // when expanding with only the list on screen, show the placeholder next to it
    func splitViewController(_ splitViewController: UISplitViewController,
                             separateSecondaryFrom primaryViewController: UIViewController) -> UIViewController? {
        guard let primary = primaryViewController as? UINavigationController, primary.viewControllers.count <= 1 else {
            return nil
        }
        return Self.makePlaceholder()
    }
}
