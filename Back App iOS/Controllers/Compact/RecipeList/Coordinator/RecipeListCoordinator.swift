// Copyright © 2022 Moritz Schaub. All rights reserved.
// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import BackAppCore
import BakingRecipeFoundation

final class RecipeListCoordinator: Coordinator {

    var navigationController: UINavigationController

    var splitViewController: BASplitViewController

    var childCoordinators = [Coordinator]()

    /// the recipe list, which marks the recipe shown in the secondary column
    private(set) weak var recipeListViewController: RecipeListViewController?

    let delegate: RecipeListCoordinatorDelegate

    /// recipe created with the add button, it is deleted if it is still blank once it is no longer shown.
    /// Its editor is kept until then, so the input it still has to save isn't lost.
    var newRecipe: (id: Int64, editor: EditRecipeViewController)?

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
        guard let newRecipe, newRecipe.id == recipeId else { return }
        self.newRecipe = nil

        // a new recipe without user input is removed again (it replaces cancelling).
        // Ending editing saves the text fields' input (the user may have left right after typing),
        // so only check the recipe after that and the work the fields queued on the main queue.
        // Any editor of the recipe can have saved input.
        newRecipe.editor.viewIfLoaded?.endEditing(true)
        TextFieldCell.afterPendingUpdates { [self] in
            withExtendedLifetime(newRecipe.editor) {
                guard recipeListViewController?.shownRecipeId != recipeId,
                      delegate.appData.isBlankRecipe(id: recipeId),
                      let recipe = delegate.appData.record(with: recipeId, of: Recipe.self)
                else { return }
                delegate.appData.delete(recipe)

                // don't reopen it after a relaunch, SQLite may give its id to the next recipe
                if let windowScene = splitViewController.view.window?.windowScene,
                   RecipeStateRestoration.recipeId(from: windowScene.userActivity) == recipeId {
                    windowScene.userActivity = nil
                }
            }
        }
    }

}
