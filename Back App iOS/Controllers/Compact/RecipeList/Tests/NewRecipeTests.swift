// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import UIKit
import GRDB
@testable import Back_App
@preconcurrency @testable import BackAppCore
import BakingRecipeFoundation

/// Suites that show their split view in the host app's window scene, so the views go through their appearance
/// callbacks and the recipe screen saves its state restoration activity in that scene.
/// They run one after another, otherwise one suite could change the scene's activity while another checks it.
@MainActor
@Suite(.serialized)
enum HostSceneTests {}

extension HostSceneTests {

    /// The add button opens the editor of a new recipe in the split view instead of a full screen modal.
    /// Back shows the recipe once it has input, a recipe without input is deleted once it is no longer shown.
    ///
    /// Uses its own in-memory database: the other app tests reset the shared database
    /// with `BackAppData.shared(includeTestingRecipe:)` while these tests wait for the list.
    @MainActor
    @Suite(.serialized)
    struct NewRecipeTests {

        /// provides the database like `BackAppCoordinator`
        private final class AppDataProvider: RecipeListCoordinatorDelegate {
            let appData: BackAppData
            init(appData: BackAppData) { self.appData = appData }
        }

        let appData: BackAppData
        let existingRecipe: Recipe
        let navigationController: UINavigationController
        let splitViewController: BASplitViewController
        let coordinator: RecipeListCoordinator
        let window: UIWindow

        init() throws {
            appData = try BackAppData(DatabaseQueue())

            var recipe = Recipe(name: "Existing", number: 0)
            appData.insert(&recipe)
            existingRecipe = recipe

            // set up like BackAppCoordinator does
            navigationController = UINavigationController()
            splitViewController = BASplitViewController(style: .doubleColumn)
            splitViewController.preferredDisplayMode = .oneBesideSecondary
            splitViewController.setViewController(navigationController, for: .primary)
            splitViewController.setViewController(UIViewController(), for: .secondary)

            coordinator = RecipeListCoordinator(navigationController: navigationController,
                                                splitViewController: splitViewController,
                                                delegate: AppDataProvider(appData: appData))
            coordinator.start()

            // a window without a scene is never on screen, so popping back to the list wouldn't call its viewWillAppear
            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                window = UIWindow(windowScene: windowScene)
            } else {
                window = UIWindow(frame: UIScreen.main.bounds)
            }
            window.rootViewController = splitViewController
        }

        private var recipeList: RecipeListViewController {
            get throws { try #require(coordinator.recipeListViewController) }
        }

        /// shows the split view with the given width, regular width shows the list beside the recipe
        private func show(horizontalSizeClass: UIUserInterfaceSizeClass) async throws {
            splitViewController.traitOverrides.horizontalSizeClass = horizontalSizeClass
            window.makeKeyAndVisible()
            window.layoutIfNeeded()
            try await waitUntil { splitViewController.isCollapsed == (horizontalSizeClass == .compact) }
        }

        /// navigation stack of the detail column in an expanded split view
        private var detailViewControllers: [UIViewController] {
            (splitViewController.viewController(for: .secondary) as? UINavigationController)?.viewControllers ?? []
        }

        private var recipeIds: [Int64] {
            appData.allRecipes.compactMap(\.id)
        }

        private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(timeout)
            while condition() == false, Date() < deadline {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
        }

        /// taps the add button and returns the new recipe's id and editor
        ///
        /// The id comes from the list's shown recipe: SQLite may give the new recipe the id of a deleted blank one.
        private func addRecipe() async throws -> (recipeId: Int64, editor: EditRecipeViewController) {
            let editorBefore = detailViewControllers.last
            try coordinator.showNewRecipe(from: recipeList)

            try await waitUntil {
                detailViewControllers.last is EditRecipeViewController && detailViewControllers.last !== editorBefore
            }
            let editor = try #require(detailViewControllers.last as? EditRecipeViewController)
            let recipeId = try #require(try recipeList.shownRecipeId)
            return (recipeId, editor)
        }

        @Test func addingARecipeShowsOnlyItsEditor() async throws {
            try await show(horizontalSizeClass: .regular)

            let (recipeId, _) = try await addRecipe()

            #expect(detailViewControllers.count == 1)
            #expect(try recipeList.shownRecipeId == recipeId)
            // the row of the new recipe is selected once the list shows it
            try await waitUntil { (try? recipeList.tableView.indexPathForSelectedRow) != nil }
            let selectedIndexPath = try recipeList.tableView.indexPathForSelectedRow
            #expect(selectedIndexPath == (try recipeList.dataSource.indexPath(forRecipeId: recipeId)))
        }

        @Test func firstInputPutsTheRecipeDetailBelowTheEditor() async throws {
            try await show(horizontalSizeClass: .regular)
            let (recipeId, editor) = try await addRecipe()

            editor.registerUserInput()

            #expect(detailViewControllers.count == 2)
            let recipeDetail = try #require(detailViewControllers.first as? RecipeDetailViewController)
            #expect(recipeDetail.recipeId == recipeId)
            #expect(detailViewControllers.last === editor)
        }

        @Test func blankRecipeIsDeletedWhenAnotherRecipeIsShown() async throws {
            try await show(horizontalSizeClass: .regular)
            let (recipeId, _) = try await addRecipe()

            coordinator.showRecipeDetail(for: existingRecipe)

            #expect(!recipeIds.contains(recipeId))
            #expect(recipeIds.contains(try #require(existingRecipe.id)))
        }

        @Test func blankRecipeIsDeletedWhenAddingAnotherOne() async throws {
            try await show(horizontalSizeClass: .regular)
            _ = try await addRecipe()

            let (secondRecipeId, _) = try await addRecipe()

            // the first recipe is gone, its id may have been reused for the second one
            #expect(recipeIds.sorted() == [try #require(existingRecipe.id), secondRecipeId].sorted())
        }

        @Test func blankRecipeIsDeletedAfterGoingBackToTheList() async throws {
            try await show(horizontalSizeClass: .compact)
            try coordinator.showNewRecipe(from: recipeList)
            try await waitUntil { navigationController.topViewController is EditRecipeViewController }
            let recipeId = try #require(try recipeList.shownRecipeId)

            // Back from the editor, animated like the back button so the list goes through its appearance callbacks
            navigationController.popViewController(animated: true)

            try await waitUntil { !recipeIds.contains(recipeId) }
            #expect(!recipeIds.contains(recipeId))
        }

        @Test func recipeWithInputIsKept() async throws {
            try await show(horizontalSizeClass: .regular)
            let (recipeId, editor) = try await addRecipe()
            editor.registerUserInput()

            coordinator.showRecipeDetail(for: existingRecipe)

            #expect(recipeIds.contains(recipeId))
        }

        /// The editor of a deleted blank recipe can still report input, e.g. from a cell's delayed callback.
        /// That mustn't make the coordinator forget the next blank recipe.
        @Test func inputInTheEditorOfADeletedRecipeKeepsTheNextBlankRecipeTracked() async throws {
            try await show(horizontalSizeClass: .regular)
            let (_, firstEditor) = try await addRecipe()
            let (secondRecipeId, _) = try await addRecipe()

            firstEditor.registerUserInput()
            coordinator.showRecipeDetail(for: existingRecipe)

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
