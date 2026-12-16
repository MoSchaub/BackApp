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
enum HostSceneTests {

    /// waits until `condition` is true or `timeout` passed, the caller checks the condition again
    static func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while condition() == false, Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// runs the work already queued on the main queue and the work that queues again from there,
    /// e.g. a notification observer that handles the notification on the main queue;
    /// for checking that something did *not* change, where there is no condition to wait for
    static func drainMainQueue(passes: Int = 2) async {
        for _ in 0..<passes {
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
        }
    }

    /// waits until the text fields saved their changes and work queued after them ran,
    /// e.g. the coordinator's check whether a new recipe is still blank
    static func waitForPendingUpdates() async {
        await withCheckedContinuation { continuation in
            TextFieldCell.afterPendingUpdates { continuation.resume() }
        }
    }

    /// The recipe list's split view, set up like `BackAppCoordinator` does, in a window of the host app's scene.
    ///
    /// Uses its own in-memory database: the other app tests reset the shared database
    /// with `BackAppData.shared(includeTestingRecipe:)` while these tests wait for the list.
    @MainActor
    final class SplitView {

        /// provides the database like `BackAppCoordinator`
        private final class AppDataProvider: RecipeListCoordinatorDelegate {
            let appData: BackAppData
            init(appData: BackAppData) { self.appData = appData }
        }

        let appData: BackAppData
        let navigationController: UINavigationController
        let splitViewController: BASplitViewController
        let coordinator: RecipeListCoordinator
        let windowScene: UIWindowScene
        let window: UIWindow
        private let splitViewDelegate: RecipeSplitViewDelegate

        init() throws {
            appData = try BackAppData(DatabaseQueue())

            navigationController = UINavigationController()
            splitViewController = BASplitViewController(style: .doubleColumn)
            splitViewController.preferredDisplayMode = .oneBesideSecondary
            splitViewController.setViewController(navigationController, for: .primary)
            splitViewController.setViewController(RecipeSplitViewDelegate.makePlaceholder(), for: .secondary)

            let coordinator = RecipeListCoordinator(navigationController: navigationController,
                                                    splitViewController: splitViewController,
                                                    delegate: AppDataProvider(appData: appData))
            coordinator.start()
            self.coordinator = coordinator

            splitViewDelegate = RecipeSplitViewDelegate(
                isShowingRecipe: { [weak coordinator] in coordinator?.recipeListViewController?.shownRecipeId != nil },
                didCollapseOrExpand: { [weak coordinator] in coordinator?.recipeListViewController?.configureNavigationBar() })
            splitViewController.delegate = splitViewDelegate

            // a window without a scene is never on screen, so popping back to the list wouldn't call its
            // viewWillAppear, and the recipe screen saves the state restoration activity in the window's scene
            windowScene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            windowScene.userActivity = nil
            window = UIWindow(windowScene: windowScene)
            window.rootViewController = splitViewController
        }

        var recipeList: RecipeListViewController {
            get throws { try #require(coordinator.recipeListViewController) }
        }

        /// navigation stack of the detail column in an expanded split view
        var detailViewControllers: [UIViewController] {
            (splitViewController.viewController(for: .secondary) as? UINavigationController)?.viewControllers ?? []
        }

        var recipeIds: [Int64] {
            appData.allRecipes.compactMap(\.id)
        }

        /// shows the split view with the given width, regular width shows the list beside the recipe
        func show(horizontalSizeClass: UIUserInterfaceSizeClass) async throws {
            splitViewController.traitOverrides.horizontalSizeClass = horizontalSizeClass
            window.makeKeyAndVisible()
            window.layoutIfNeeded()
            try await waitUntil { self.splitViewController.isCollapsed == (horizontalSizeClass == .compact) }
        }
    }
}
