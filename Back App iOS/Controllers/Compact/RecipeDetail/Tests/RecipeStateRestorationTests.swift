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

extension HostSceneTests {

    /// The recipe screen saves the shown recipe in its scene's activity, which `SceneDelegate` hands to iOS
    /// for state restoration (#29). Reading the recipe back from the activity is covered by `StateRestorationTests`.
    ///
    /// These replace the UI tests that relaunch the app: the simulator often doesn't store the activity
    /// before the test kills the app, because apps aren't suspended while UI testing.
    @MainActor
    @Suite(.serialized)
    struct RecipeStateRestorationTests {

        /// provides the database like `BackAppCoordinator`
        private final class AppDataProvider: RecipeListCoordinatorDelegate {
            let appData: BackAppData
            init(appData: BackAppData) { self.appData = appData }
        }

        let appData: BackAppData
        let recipe: Recipe
        let navigationController: UINavigationController
        let splitViewController: BASplitViewController
        let coordinator: RecipeListCoordinator
        let window: UIWindow
        let windowScene: UIWindowScene

        init() throws {
            appData = try BackAppData(DatabaseQueue())

            var recipe = Recipe(name: "Restored", number: 0)
            appData.insert(&recipe)
            self.recipe = recipe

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

            // the recipe screen saves the activity in its window's scene
            windowScene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            windowScene.userActivity = nil
            window = UIWindow(windowScene: windowScene)
            window.rootViewController = splitViewController
        }

        /// shows the split view with the given width, regular width shows the list beside the recipe
        private func show(horizontalSizeClass: UIUserInterfaceSizeClass) async throws {
            splitViewController.traitOverrides.horizontalSizeClass = horizontalSizeClass
            window.makeKeyAndVisible()
            window.layoutIfNeeded()
            try await waitUntil { splitViewController.isCollapsed == (horizontalSizeClass == .compact) }
        }

        /// id of the recipe iOS would reopen after terminating the app in the background
        private var savedRecipeId: Int64? {
            RecipeStateRestoration.recipeId(from: windowScene.userActivity)
        }

        private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(timeout)
            while condition() == false, Date() < deadline {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
        }

        /// shows the recipe like the app does after tapping its row or restoring it on launch
        private func showRecipe() async throws {
            coordinator.showRecipeDetail(for: recipe, animated: false)
            try await waitUntil { savedRecipeId != nil }
        }

        @Test(arguments: [UIUserInterfaceSizeClass.regular, .compact])
        func shownRecipeIsSaved(horizontalSizeClass: UIUserInterfaceSizeClass) async throws {
            try await show(horizontalSizeClass: horizontalSizeClass)

            try await showRecipe()

            #expect(savedRecipeId == recipe.id)
        }

        @Test func goingBackToTheListForgetsTheRecipe() async throws {
            try await show(horizontalSizeClass: .compact)
            try await showRecipe()

            navigationController.popViewController(animated: true)

            try await waitUntil { savedRecipeId == nil }
            #expect(savedRecipeId == nil)
        }
    }
}
