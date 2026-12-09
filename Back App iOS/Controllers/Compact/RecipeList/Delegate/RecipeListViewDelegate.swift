// Copyright © 2022 Moritz Schaub. All rights reserved.
// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import BackAppCore

protocol RecipeListViewDelegate {

    func navigateToSettings(from recipeListViewController: RecipeListViewController)

    func navigateToRecipeDetail(from recipeListViewController: RecipeListViewController, with: BackAppData.RecipeListItem)

    /// creates a new recipe and opens its editor
    func showNewRecipe(from recipeListViewController: RecipeListViewController)

    /// the recipe with `recipeId` is no longer shown beside or instead of the list
    func didStopShowingRecipe(id recipeId: Int64)

    func presentRoomTempSheet(from recipeListViewController: RecipeListViewController)

    func presentImportAlert(for result: ImportResult, from recipeListViewController: RecipeListViewController)

    func editRecipeViewController(for recipeId: Int64) -> EditRecipeViewController

}
