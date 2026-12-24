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

extension HostSceneTests {

    /// The add button opens the editor of a new recipe in the split view instead of a full screen modal.
    /// Back shows the recipe once it has input, a recipe that is still blank is deleted once it is no longer shown.
    @MainActor
    @Suite(.serialized)
    struct NewRecipeTests {

        let splitView: SplitView
        let existingRecipe: Recipe

        init() throws {
            splitView = try SplitView()
            var recipe = Recipe(name: "Existing", number: 0)
            splitView.appData.insert(&recipe)
            existingRecipe = recipe
        }

        private var appData: BackAppData { splitView.appData }
        private var coordinator: RecipeListCoordinator { splitView.coordinator }
        private var recipeIds: [Int64] { splitView.recipeIds }
        private var detailViewControllers: [UIViewController] { splitView.detailViewControllers }

        /// taps the add button and returns the new recipe's id and editor
        ///
        /// The id comes from the list's shown recipe: SQLite may give the new recipe the id of a deleted blank one.
        private func addRecipe() async throws -> (recipeId: Int64, editor: EditRecipeViewController) {
            let editorBefore = detailViewControllers.last
            try coordinator.showNewRecipe(from: splitView.recipeList)

            try await waitUntil {
                detailViewControllers.last is EditRecipeViewController && detailViewControllers.last !== editorBefore
            }
            let editor = try #require(detailViewControllers.last as? EditRecipeViewController)
            let recipeId = try #require(try splitView.recipeList.shownRecipeId)
            return (recipeId, editor)
        }

        /// saves a name for the recipe, like any of its editors does
        private func enterName(_ name: String, for recipeId: Int64) throws {
            var recipe = try #require(appData.record(with: recipeId, of: Recipe.self))
            recipe.name = name
            appData.update(recipe)
        }

        @Test func addingARecipeShowsOnlyItsEditor() async throws {
            try await splitView.show(horizontalSizeClass: .regular)

            let (recipeId, _) = try await addRecipe()

            #expect(detailViewControllers.count == 1)
            #expect(try splitView.recipeList.shownRecipeId == recipeId)
            // the row of the new recipe is selected once the list shows it
            try await waitUntil { (try? splitView.recipeList.tableView.indexPathForSelectedRow) != nil }
            let selectedIndexPath = try splitView.recipeList.tableView.indexPathForSelectedRow
            #expect(selectedIndexPath == (try splitView.recipeList.dataSource.indexPath(forRecipeId: recipeId)))
        }

        @Test func firstInputPutsTheRecipeDetailBelowTheEditor() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let (recipeId, editor) = try await addRecipe()

            editor.registerUserInput()

            #expect(detailViewControllers.count == 2)
            let recipeDetail = try #require(detailViewControllers.first as? RecipeDetailViewController)
            #expect(recipeDetail.recipeId == recipeId)
            #expect(detailViewControllers.last === editor)
        }

        @Test func blankRecipeIsDeletedWhenAnotherRecipeIsShown() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let (recipeId, _) = try await addRecipe()

            coordinator.showRecipeDetail(for: existingRecipe)

            try await waitUntil { !recipeIds.contains(recipeId) }
            #expect(!recipeIds.contains(recipeId))
            #expect(recipeIds.contains(try #require(existingRecipe.id)))
        }

        @Test func blankRecipeIsDeletedWhenAddingAnotherOne() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            _ = try await addRecipe()

            let (secondRecipeId, _) = try await addRecipe()

            // the first recipe is gone, its id may have been reused for the second one
            let expectedRecipeIds = [try #require(existingRecipe.id), secondRecipeId].sorted()
            try await waitUntil { recipeIds.sorted() == expectedRecipeIds }
            #expect(recipeIds.sorted() == expectedRecipeIds)
        }

        @Test func blankRecipeIsDeletedAfterGoingBackToTheList() async throws {
            try await splitView.show(horizontalSizeClass: .compact)
            try coordinator.showNewRecipe(from: splitView.recipeList)
            try await waitUntil { splitView.navigationController.topViewController is EditRecipeViewController }
            let recipeId = try #require(try splitView.recipeList.shownRecipeId)

            // Back from the editor, animated like the back button so the list goes through its appearance callbacks
            splitView.navigationController.popViewController(animated: true)

            try await waitUntil { !recipeIds.contains(recipeId) }
            #expect(!recipeIds.contains(recipeId))
        }

        @Test func recipeWithInputIsKept() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let (recipeId, editor) = try await addRecipe()
            try enterName("Rye", for: recipeId)
            editor.registerUserInput()

            coordinator.showRecipeDetail(for: existingRecipe)
            await waitForPendingUpdates()

            #expect(recipeIds.contains(recipeId))
        }

        /// e.g. on iPad the new recipe's row was tapped, which opens it in a new detail screen and editor
        @Test func recipeWithInputFromAnotherEditorIsKept() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let (recipeId, _) = try await addRecipe()
            coordinator.showRecipeDetail(for: try #require(appData.record(with: recipeId, of: Recipe.self)))
            try enterName("Rye", for: recipeId)

            coordinator.showRecipeDetail(for: existingRecipe)
            await waitForPendingUpdates()

            #expect(recipeIds.contains(recipeId))
        }

        /// text fields only save once editing ended, which can be after the user left the new recipe
        @Test func inputSavedAfterLeavingKeepsTheRecipe() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let (recipeId, editor) = try await addRecipe()
            try await waitUntil { nameField(in: editor) != nil }
            // not named like nameField(in:), older Swift compilers report a circular reference
            let field = try #require(nameField(in: editor))
            field.becomeFirstResponder()
            field.text = "Rye"

            // the name is only saved after the user left the recipe
            TextFieldCell.updateQueue.suspend()
            coordinator.showRecipeDetail(for: existingRecipe)
            TextFieldCell.updateQueue.resume()
            await waitForPendingUpdates()

            #expect(recipeIds.contains(recipeId))
            #expect(appData.record(with: recipeId, of: Recipe.self)?.name == "Rye")
        }

        /// the quantity is saved one main queue pass later than the name, the recipe was deleted as blank before that
        @Test func quantitySavedAfterLeavingKeepsTheRecipe() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let (recipeId, editor) = try await addRecipe()
            try await waitUntil { quantityField(in: editor) != nil }
            let field = try #require(quantityField(in: editor))
            field.becomeFirstResponder()
            field.text = "5"

            // the save and the check for a blank recipe are both on the main queue before either of them runs
            TextFieldCell.updateQueue.suspend()
            coordinator.showRecipeDetail(for: existingRecipe)
            TextFieldCell.updateQueue.resume()
            TextFieldCell.updateQueue.sync {}
            await waitForPendingUpdates()

            #expect(recipeIds.contains(recipeId))
            #expect(appData.record(with: recipeId, of: Recipe.self)?.times == 5)
        }

        private func quantityField(in editor: EditRecipeViewController) -> UITextField? {
            editor.tableView.visibleCells
                .compactMap { ($0 as? TextFieldCell)?.textField }
                .first { $0.accessibilityIdentifier == AccessibilityID.recipeQuantityField }
        }

        private func nameField(in editor: EditRecipeViewController) -> UITextField? {
            editor.tableView.visibleCells
                .compactMap { ($0 as? TextFieldCell)?.textField }
                .first { $0.accessibilityIdentifier == AccessibilityID.nameField }
        }

        /// The editor of a deleted blank recipe can still report input, e.g. from a cell's delayed callback.
        /// That mustn't keep the next blank recipe.
        @Test func inputInTheEditorOfADeletedRecipeDoesNotKeepTheNextBlankRecipe() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let (_, firstEditor) = try await addRecipe()
            let (secondRecipeId, _) = try await addRecipe()

            firstEditor.registerUserInput()
            coordinator.showRecipeDetail(for: existingRecipe)

            try await waitUntil { !recipeIds.contains(secondRecipeId) }
            #expect(!recipeIds.contains(secondRecipeId))
        }

        @Test func firstInputIsReportedOnce() throws {
            let editor = EditRecipeViewController(recipeId: try #require(existingRecipe.id), appData: appData)
            var reports = 0
            editor.didReceiveFirstInput = { reports += 1 }
            #expect(!editor.hasUserInput)

            editor.registerUserInput()
            editor.registerUserInput()

            #expect(editor.hasUserInput)
            #expect(reports == 1)
        }
    }
}
