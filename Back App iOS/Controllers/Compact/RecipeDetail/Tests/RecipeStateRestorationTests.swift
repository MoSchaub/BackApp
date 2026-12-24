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

        /// shows the editor of a new recipe like the add button, returns its id
        private func addRecipe() async throws -> Int64 {
            try splitView.coordinator.showNewRecipe(from: splitView.recipeList)
            try await waitUntil { splitView.detailViewControllers.last is EditRecipeViewController }
            return try #require(try splitView.recipeList.shownRecipeId)
        }

        /// the new recipe's detail screen only appears after Back, so it is saved when its editor is shown
        @Test func newRecipeIsSavedRightAway() async throws {
            try await splitView.show(horizontalSizeClass: .regular)

            let newRecipeId = try await addRecipe()

            #expect(savedRecipeId == newRecipeId)
        }

        @Test func deletedBlankRecipeIsForgotten() async throws {
            try await splitView.show(horizontalSizeClass: .compact)
            try splitView.coordinator.showNewRecipe(from: splitView.recipeList)
            try await waitUntil { splitView.navigationController.topViewController is EditRecipeViewController }
            let newRecipeId = try #require(try splitView.recipeList.shownRecipeId)

            splitView.navigationController.popViewController(animated: true)

            try await waitUntil { !splitView.recipeIds.contains(newRecipeId) && savedRecipeId == nil }
            #expect(!splitView.recipeIds.contains(newRecipeId))
            #expect(savedRecipeId == nil)
        }

        /// e.g. iOS terminated the app while the user looked at a new recipe they hadn't typed into yet
        @Test func restoringABlankRecipeOpensItsEditorAgain() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let blankRecipe = try splitView.appData.addBlankRecipe()
            let blankRecipeId = try #require(blankRecipe.id)

            splitView.coordinator.restore(blankRecipe)

            #expect(splitView.detailViewControllers.last is EditRecipeViewController)
            #expect(try splitView.recipeList.shownRecipeId == blankRecipeId)
            // it is still deleted if the user leaves it blank
            splitView.coordinator.showRecipeDetail(for: recipe)
            try await waitUntil { !splitView.recipeIds.contains(blankRecipeId) }
            #expect(!splitView.recipeIds.contains(blankRecipeId))
        }

        @Test func restoringARecipeWithInputShowsIt() async throws {
            try await splitView.show(horizontalSizeClass: .regular)

            splitView.coordinator.restore(recipe)

            #expect(splitView.detailViewControllers.first is RecipeDetailViewController)
            #expect(try splitView.recipeList.shownRecipeId == recipe.id)
        }

        // MARK: Schedule (#62)

        private var savedScheduleTimes: Decimal? {
            RecipeStateRestoration.scheduleTimes(from: splitView.windowScene.userActivity)
        }

        /// iOS reopens the schedule with its pieces and doesn't change the date it was made for
        @Test(arguments: [UIUserInterfaceSizeClass.regular, .compact])
        func restoringASchedule(horizontalSizeClass: UIUserInterfaceSizeClass) async throws {
            try await splitView.show(horizontalSizeClass: horizontalSizeClass)
            var recipe = recipe
            recipe.date = Date(timeIntervalSince1970: 1_000_000)
            recipe.inverted = true
            splitView.appData.update(recipe)

            splitView.coordinator.restore(recipe, scheduleTimes: 2.5)
            try await waitUntil { savedScheduleTimes != nil }

            #expect(savedScheduleTimes == 2.5)
            #expect(savedRecipeId == recipe.id)
            #expect(try splitView.recipeList.shownRecipeId == recipe.id)
            let recipeId = try #require(recipe.id)
            let saved = try #require(splitView.appData.record(with: recipeId, of: Recipe.self))
            #expect(saved.date == recipe.date)
            #expect(saved.inverted)
        }

        @Test func goingBackFromTheScheduleForgetsIt() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            splitView.coordinator.restore(recipe, scheduleTimes: 2)
            try await waitUntil { savedScheduleTimes != nil }

            splitView.detailViewControllers.last?.navigationController?.popViewController(animated: false)

            try await waitUntil { savedScheduleTimes == nil }
            #expect(savedScheduleTimes == nil)
            #expect(savedRecipeId == recipe.id)
            // the form still has the pieces of the schedule
            let form = try #require(splitView.detailViewControllers.last as? ScheduleFormViewController)
            #expect(form.times == 2)
        }

        /// like choosing the list in the menu of the back button
        @Test func leavingTheScheduleForTheListForgetsTheRecipe() async throws {
            try await splitView.show(horizontalSizeClass: .compact)
            splitView.coordinator.restore(recipe, scheduleTimes: 2)
            try await waitUntil { savedScheduleTimes != nil }

            splitView.navigationController.popToRootViewController(animated: true)

            try await waitUntil { savedRecipeId == nil }
            #expect(savedRecipeId == nil)
        }
    }
}
