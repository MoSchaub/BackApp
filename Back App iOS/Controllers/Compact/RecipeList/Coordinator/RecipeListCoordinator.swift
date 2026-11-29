// Copyright © 2022 Moritz Schaub. All rights reserved.
// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import BakingRecipeFoundation

final class RecipeListCoordinator: Coordinator {

    var navigationController: UINavigationController

    var splitViewController: BASplitViewController

    var childCoordinators = [Coordinator]()

    /// the recipe list, which marks the recipe shown in the secondary column
    private(set) weak var recipeListViewController: RecipeListViewController?

    let delegate: RecipeListCoordinatorDelegate

    /// id of a recipe created with the add button that has no user input yet,
    /// it is deleted once it is no longer shown
    var blankNewRecipeId: Int64?

    init(navigationController: UINavigationController, splitViewController: BASplitViewController,
         delegate: RecipeListCoordinatorDelegate) {
        self.navigationController = navigationController
        self.splitViewController = splitViewController
        self.delegate = delegate
    }

    func start() {
        let recipeListVC = RecipeListViewController(appData: delegate.appData, delegate: self)
        recipeListViewController = recipeListVC
        navigationController.pushViewController(recipeListVC, animated: false)
    }

    func stop() {}
}

extension RecipeListCoordinator: RecipeListViewDelegate {

    func editRecipeViewController(for recipeId: Int64) -> EditRecipeViewController {
        EditRecipeViewController(recipeId: recipeId, appData: delegate.appData) {

            // Dismiss detail closure used if recipe is deleted
            if self.splitViewController.isCollapsed {
                // splitViewController is collapsed so we need to pop our viewControllers from the navigation Stack,
                // the recipe's detail screen can be below the editor
                if let recipeListViewController = self.recipeListViewController {
                    self.navigationController.popToViewController(recipeListViewController, animated: true)
                } else {
                    self.navigationController.popViewController(animated: true)
                }
            } else {
                // otherwise we need to pop the detail viewController
                NotificationCenter.default.post(name: .homeShouldPopSplitVC, object: nil)
            }
        }
    }

    func didStopShowingRecipe(id recipeId: Int64) {
        // a new recipe without user input is removed again (it replaces cancelling)
        guard recipeId == blankNewRecipeId else { return }
        blankNewRecipeId = nil
        if let recipe = delegate.appData.record(with: recipeId, of: Recipe.self) {
            delegate.appData.delete(recipe)
        }
    }

}
