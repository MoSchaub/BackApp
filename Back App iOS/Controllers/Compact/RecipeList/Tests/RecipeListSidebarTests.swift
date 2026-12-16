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

    /// The recipe list as the sidebar of the split view (iPad, unfolded iPhone Duo) and as a single screen
    /// (iPhone, folded iPhone Duo): its navigation bar, and the placeholder in the detail column.
    @MainActor
    @Suite(.serialized)
    struct RecipeListSidebarTests {

        let splitView: SplitView
        let recipe: Recipe

        init() throws {
            splitView = try SplitView()
            var recipe = Recipe(name: "Rye", number: 0)
            splitView.appData.insert(&recipe)
            self.recipe = recipe
        }

        private var navigationItem: UINavigationItem {
            get throws { try splitView.recipeList.navigationItem }
        }

        private func identifiers(of items: [UIBarButtonItem]?) -> [String] {
            (items ?? []).compactMap(\.accessibilityIdentifier)
        }

        /// the bar is configured asynchronously, wait until it has the given trailing buttons
        private func waitForRightBarButtons(_ expected: [String]) async throws {
            try await waitUntil { identifiers(of: try? navigationItem.rightBarButtonItems) == expected }
        }

        private var detailIsPlaceholder: Bool {
            RecipeSplitViewDelegate.isPlaceholder(splitView.splitViewController.viewController(for: .secondary))
        }

        // MARK: Navigation bar

        /// the gear on the left, + and the pencil on the right; the sidebar has the same buttons as a single screen,
        /// so the gear stays in place when the iPhone Duo folds or unfolds
        private func expectSettingsAddAndPencil() throws {
            #expect(identifiers(of: try navigationItem.leftBarButtonItems) == [AccessibilityID.settingsButton])
            #expect(identifiers(of: try navigationItem.rightBarButtonItems)
                    == [AccessibilityID.addRecipeButton, AccessibilityID.editRecipeListAction])
        }

        @Test func sidebarBarHasSettingsAddAndPencil() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            // the test simulator is too narrow to show the sidebar, so the list doesn't appear and build its bar
            try splitView.recipeList.configureNavigationBar()

            try await waitForRightBarButtons([AccessibilityID.addRecipeButton, AccessibilityID.editRecipeListAction])
            try expectSettingsAddAndPencil()
        }

        /// while editing, Done replaces the pencil
        @Test func sidebarWhileEditingShowsDoneInsteadOfThePencil() async throws {
            try await splitView.show(horizontalSizeClass: .regular)
            let recipeList = try splitView.recipeList

            recipeList.setEditing(true, animated: false)

            try await waitUntil { (try? navigationItem.rightBarButtonItems)?.last == recipeList.editButtonItem }
            #expect(try navigationItem.rightBarButtonItems?.last == recipeList.editButtonItem)
            #expect(!identifiers(of: try navigationItem.rightBarButtonItems).contains(AccessibilityID.editRecipeListAction))
            #expect(identifiers(of: try navigationItem.leftBarButtonItems) == [AccessibilityID.settingsButton])
        }

        @Test func singleScreenBarHasSettingsAddAndPencil() async throws {
            try await splitView.show(horizontalSizeClass: .compact)

            try await waitUntil { (try? navigationItem.leftBarButtonItems?.isEmpty) == false }
            try expectSettingsAddAndPencil()
        }

        /// the search filters the list, so it stays in the sidebar, but on a single screen it may move to the
        /// toolbar at the bottom
        @available(iOS 26.0, *)
        @Test(arguments: [UIUserInterfaceSizeClass.regular, .compact])
        func searchOnlyStaysInTheSidebar(horizontalSizeClass: UIUserInterfaceSizeClass) async throws {
            try await splitView.show(horizontalSizeClass: horizontalSizeClass)
            let expected = horizontalSizeClass == .compact

            try await waitUntil { (try? navigationItem.searchBarPlacementAllowsExternalIntegration) == expected }
            #expect(try navigationItem.searchBarPlacementAllowsExternalIntegration == expected)
        }

        /// switching between sidebar and single screen rebuilds the bar with the same buttons
        @Test func expandingKeepsTheButtons() async throws {
            try await splitView.show(horizontalSizeClass: .compact)
            try await waitUntil { (try? navigationItem.leftBarButtonItems?.isEmpty) == false }

            try await splitView.show(horizontalSizeClass: .regular)
            try splitView.recipeList.configureNavigationBar()

            try await waitForRightBarButtons([AccessibilityID.addRecipeButton, AccessibilityID.editRecipeListAction])
            try expectSettingsAddAndPencil()
        }

        // MARK: Placeholder

        @Test func placeholderIsShownUntilARecipeIsPicked() async throws {
            try await splitView.show(horizontalSizeClass: .regular)

            #expect(detailIsPlaceholder)
        }

        /// e.g. on the folded iPhone Duo: open a recipe, go back to the list, unfold
        @Test func expandingAfterGoingBackShowsThePlaceholder() async throws {
            try await splitView.show(horizontalSizeClass: .compact)
            splitView.coordinator.showRecipeDetail(for: recipe, animated: false)
            try await waitUntil { splitView.navigationController.viewControllers.count > 1 }
            splitView.navigationController.popToRootViewController(animated: false)
            try await waitUntil { (try? splitView.recipeList.shownRecipeId) == nil }

            try await splitView.show(horizontalSizeClass: .regular)

            try await waitUntil { detailIsPlaceholder }
            #expect(detailIsPlaceholder)
        }

        /// e.g. on the folded iPhone Duo: open a recipe, delete it in its editor (back to the list), unfold
        @Test func expandingAfterDeletingTheShownRecipeShowsThePlaceholder() async throws {
            try await splitView.show(horizontalSizeClass: .compact)
            splitView.coordinator.showRecipeDetail(for: recipe, animated: false)
            try await waitUntil { splitView.navigationController.viewControllers.count > 1 }
            splitView.appData.delete(recipe)
            splitView.navigationController.popToRootViewController(animated: false)
            try await waitUntil { (try? splitView.recipeList.shownRecipeId) == nil }

            try await splitView.show(horizontalSizeClass: .regular)

            try await waitUntil { detailIsPlaceholder }
            #expect(detailIsPlaceholder)
        }

        @Test func expandingWithAShownRecipeKeepsIt() async throws {
            try await splitView.show(horizontalSizeClass: .compact)
            splitView.coordinator.showRecipeDetail(for: recipe, animated: false)
            try await waitUntil { splitView.navigationController.viewControllers.count > 1 }
            // the list's appearance on launch mustn't forget the recipe shown right after it,
            // it checks that after the push finished or on the main queue
            try await waitUntil { splitView.navigationController.transitionCoordinator == nil }
            await drainMainQueue()
            #expect(try splitView.recipeList.shownRecipeId == recipe.id)

            try await splitView.show(horizontalSizeClass: .regular)

            #expect(!detailIsPlaceholder)
            #expect(try splitView.recipeList.shownRecipeId == recipe.id)
        }
    }
}
