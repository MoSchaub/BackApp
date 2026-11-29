// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import UIKit
@testable import Back_App
@preconcurrency @testable import BackAppCore
import BakingRecipeFoundation

extension HostSceneTests {

    /// The recipe screen saves the shown recipe in its scene's activity, which `SceneDelegate` hands to iOS
    /// for state restoration (#29). Reading the recipe back from the activity is covered by `StateRestorationTests`.
    ///
    /// These replace the UI tests that relaunch the app: the simulator often doesn't store the activity
    /// before the test kills the app, because apps aren't suspended while UI testing.
    @MainActor
    @Suite(.serialized)
    struct RecipeStateRestorationTests {

        let splitView: SplitView
        let recipe: Recipe

        init() throws {
            splitView = try SplitView()
            var recipe = Recipe(name: "Restored", number: 0)
            splitView.appData.insert(&recipe)
            self.recipe = recipe
        }

        /// id of the recipe iOS would reopen after terminating the app in the background
        private var savedRecipeId: Int64? {
            RecipeStateRestoration.recipeId(from: splitView.windowScene.userActivity)
        }

        /// shows the recipe like the app does after tapping its row or restoring it on launch
        private func showRecipe() async throws {
            splitView.coordinator.showRecipeDetail(for: recipe, animated: false)
            try await waitUntil { savedRecipeId != nil }
        }

        @Test(arguments: [UIUserInterfaceSizeClass.regular, .compact])
        func shownRecipeIsSaved(horizontalSizeClass: UIUserInterfaceSizeClass) async throws {
            try await splitView.show(horizontalSizeClass: horizontalSizeClass)

            try await showRecipe()

            #expect(savedRecipeId == recipe.id)
        }

        @Test func goingBackToTheListForgetsTheRecipe() async throws {
            try await splitView.show(horizontalSizeClass: .compact)
            try await showRecipe()

            splitView.navigationController.popViewController(animated: true)

            try await waitUntil { savedRecipeId == nil }
            #expect(savedRecipeId == nil)
        }

        /// the new recipe's detail screen only appears after Back, so its first input saves it instead
        @Test func newRecipeIsSavedAfterItsFirstInput() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            try splitView.coordinator.showNewRecipe(from: splitView.recipeList)
            try await waitUntil { splitView.detailViewControllers.last is EditRecipeViewController }
            let editor = try #require(splitView.detailViewControllers.last as? EditRecipeViewController)
            let newRecipeId = try #require(try splitView.recipeList.shownRecipeId)

            editor.registerUserInput()

            #expect(savedRecipeId == newRecipeId)
        }
    }
}
