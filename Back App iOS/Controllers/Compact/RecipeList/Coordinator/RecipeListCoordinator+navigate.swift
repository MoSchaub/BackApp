// Copyright © 2022 Moritz Schaub. All rights reserved.
// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import BackAppCore
import BakingRecipeFoundation

extension RecipeListCoordinator {
    func navigateToSettings(from recipeListViewController: RecipeListViewController) {
        recipeListViewController.present(SettingsViewController.makeSheet(appData: delegate.appData), animated: true)
    }

    func navigateToRecipeDetail(from recipeListViewController: RecipeListViewController, with item: BackAppData.RecipeListItem) {
        // called on the main thread when a row is selected, showing it right away saves a run loop turn
        dispatchPrecondition(condition: .onQueue(.main))
        showRecipeDetail(for: item.recipe, sender: recipeListViewController)
    }

    /// shows the detail screen of `recipe` in the split view's secondary column
    /// - Parameter animated: false when restoring state on launch; the recipe's row is then
    ///   also scrolled into view, since the user did not just tap it
    /// - Parameter scheduleTimes: also shows the recipe's schedule for this number of pieces, when restoring state
    func showRecipeDetail(for recipe: Recipe, sender: Any? = nil, animated: Bool = true, scheduleTimes: Decimal? = nil) {
        let recipeId = recipe.id!
        let recipeViewController = makeRecipeDetail(for: recipe, editor: editRecipeViewController(for: recipeId))

        //show the viewController wrapped in a navigationController
        let navigationController = UINavigationController(rootViewController: recipeViewController)
        if let scheduleTimes {
            navigationController.setViewControllers(
                [recipeViewController] + makeSchedule(for: recipe, times: scheduleTimes), animated: false)
        }
        if animated {
            splitViewController.showDetailViewController(navigationController, sender: sender)
        } else {
            UIView.performWithoutAnimation {
                splitViewController.showDetailViewController(navigationController, sender: sender)
            }
        }

        // keep the sidebar's selection in sync with the shown recipe
        recipeListViewController?.setShownRecipe(id: recipeId, scrollToVisible: !animated)
    }

    /// the form and the schedule made with it, like after the user filled in the form
    private func makeSchedule(for recipe: Recipe, times: Decimal) -> [UIViewController] {
        guard let recipeBinding = try? delegate.appData.recordBinding(for: recipe) else { return [] }
        return [
            ScheduleFormViewController(recipe: recipeBinding, appData: delegate.appData, restoredTimes: times),
            ScheduleViewController(recipe: recipe, roomTemp: Standarts.roomTemp, times: times, appData: delegate.appData)
        ]
    }

    /// detail screen of `recipe` that opens `editor` with its edit button
    func makeRecipeDetail(for recipe: Recipe, editor: EditRecipeViewController) -> RecipeDetailViewController {
        RecipeDetailViewController(recipeId: recipe.id!, editVC: editor, recipeName: recipe.formattedName)
    }
}
