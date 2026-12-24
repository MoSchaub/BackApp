// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import UIKit
@testable import Back_App
@preconcurrency @testable import BackAppCore
import BakingRecipeFoundation
import BakingRecipeStrings
import BakingRecipeUIFoundation

extension HostSceneTests {

    /// The screens for a recipe, its steps and ingredients on top of each other in one navigation controller.
    @MainActor
    @Suite(.serialized)
    struct RecipeEditingScreensTests {

        let splitView: SplitView
        let recipe: Recipe
        let step: Step

        init() throws {
            splitView = try SplitView()
            var recipe = Recipe(name: "Rolls", number: 0)
            splitView.appData.insert(&recipe)
            self.recipe = recipe
            var step = Step(name: "Dough", recipeId: try #require(recipe.id), number: 0)
            splitView.appData.insert(&step)
            self.step = step
        }

        /// shows the screens in the window, without the split view
        private func show(_ viewControllers: [UIViewController]) -> UINavigationController {
            let navigationController = UINavigationController()
            // compact, so the buttons are in the toolbar
            navigationController.traitOverrides.horizontalSizeClass = .compact
            navigationController.setViewControllers(viewControllers, animated: false)
            splitView.window.rootViewController = navigationController
            splitView.window.makeKeyAndVisible()
            splitView.window.layoutIfNeeded()
            return navigationController
        }

        /// Saving the name updates the screens below, which showed their toolbar on the step's screen
        @Test(.bug("https://github.com/MoSchaub/BackApp/issues/8"))
        func editingAStepDoesNotShowTheToolbarOfTheScreenBelow() async throws {
            let editor = EditRecipeViewController(recipeId: try #require(recipe.id), appData: splitView.appData)
            let navigationController = show([editor])
            try await waitUntil { !navigationController.isToolbarHidden }
            #expect(!navigationController.isToolbarHidden, "the editor has a toolbar")

            let stepScreen = StepDetailViewController(stepId: try #require(step.id), appData: splitView.appData)
            navigationController.pushViewController(stepScreen, animated: false)
            try await waitUntil { navigationController.isToolbarHidden }
            #expect(navigationController.isToolbarHidden)

            editor.updateNavBar()
            await drainMainQueue()
            #expect(navigationController.isToolbarHidden)

            navigationController.popViewController(animated: false)
            try await waitUntil { !navigationController.isToolbarHidden }
            #expect(!navigationController.isToolbarHidden, "the editor shows its toolbar again")
        }

        @Test(.bug("https://github.com/MoSchaub/BackApp/issues/14"), arguments: [true, false])
        func onlyANewIngredientStartsWithItsName(isNew: Bool) async throws {
            let ingredient = Ingredient(stepId: try #require(step.id), number: 0)
            let screen = IngredientDetailViewController(ingredient: ingredient, appData: splitView.appData,
                                                        startsEditingName: isNew) { _ in }
            _ = show([screen])

            func isEditingName() -> Bool {
                (screen.tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? TextFieldCell)?.textField.isFirstResponder ?? false
            }
            try await waitUntil(timeout: isNew ? 3 : 0.5) { isEditingName() }
            #expect(isEditingName() == isNew)
        }

        /// the cell changes its background when it is touched, it has to get its own color back
        @Test(.bug("https://github.com/MoSchaub/BackApp/issues/9"))
        func startButtonHasTheAccentColor() {
            _ = ThemeManager.default
            let cell = StartRecipeCell(text: Strings.startRecipe, reuseIdentifier: Strings.startRecipeCell)
            #expect(cell.backgroundColor == .baTintColor)

            cell.setHighlighted(true, animated: false)
            #expect(cell.backgroundColor == .selectedCellBackgroundColor)
            cell.setHighlighted(false, animated: false)
            #expect(cell.backgroundColor == .baTintColor)
        }
    }
}
