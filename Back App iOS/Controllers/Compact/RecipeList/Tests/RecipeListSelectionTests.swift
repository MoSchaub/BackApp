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

/// While the split view shows the list beside a recipe, the list keeps that recipe's row selected,
/// also when the list loads after the recipe was restored and after it reloaded (#56).
///
/// Uses its own in-memory database: the other app tests reset the shared database
/// with `BackAppData.shared(includeTestingRecipe:)` while these tests wait for the list.
///
/// Serialized: every test shows its split view in a window on the same screen.
@MainActor
@Suite(.serialized)
struct RecipeListSelectionTests {

    let appData: BackAppData
    let recipeId: Int64
    let sut: RecipeListViewController
    let splitViewController: BASplitViewController
    let window: UIWindow

    init() throws {
        appData = try BackAppData(DatabaseQueue())

        var recipe = Recipe(name: "Selected", number: 0)
        appData.insert(&recipe)
        recipeId = try #require(recipe.id)
        var otherRecipe = Recipe(name: "Other", number: 1)
        appData.insert(&otherRecipe)

        sut = RecipeListViewController(appData: appData, delegate: MockDelegate(appData: appData))

        // set up like BackAppCoordinator does
        splitViewController = BASplitViewController(style: .doubleColumn)
        splitViewController.preferredDisplayMode = .oneBesideSecondary
        splitViewController.setViewController(UINavigationController(rootViewController: sut), for: .primary)
        splitViewController.setViewController(UIViewController(), for: .secondary)

        window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = splitViewController
    }

    /// shows the split view with the given width, regular width shows the list beside the recipe
    private func show(horizontalSizeClass: UIUserInterfaceSizeClass) async throws {
        splitViewController.traitOverrides.horizontalSizeClass = horizontalSizeClass
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try await waitUntil { splitViewController.isCollapsed == (horizontalSizeClass == .compact) }
    }

    /// row of the shown recipe, nil until the list loaded
    private var recipeIndexPath: IndexPath? {
        sut.dataSource.indexPath(forRecipeId: recipeId)
    }

    private var selectedIndexPath: IndexPath? {
        sut.tableView.indexPathForSelectedRow
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while condition() == false, Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    @Test func restoredRecipeIsSelectedOnceTheListLoaded() async throws {
        try await show(horizontalSizeClass: .regular)

        // like on launch: the recipe is shown before the list loaded asynchronously
        sut.setShownRecipe(id: recipeId, scrollToVisible: true)

        try await waitUntil { recipeIndexPath != nil && selectedIndexPath != nil }
        #expect(recipeIndexPath != nil)
        #expect(selectedIndexPath == recipeIndexPath)
    }

    @Test func shownRecipeStaysSelectedAfterTheListReloaded() async throws {
        try await show(horizontalSizeClass: .regular)
        try await waitUntil { recipeIndexPath != nil }
        sut.setShownRecipe(id: recipeId)
        #expect(selectedIndexPath == recipeIndexPath)

        // renaming changes the row's item, so applying the new snapshot drops the selection
        var recipe = try #require(appData.record(with: recipeId, of: Recipe.self))
        recipe.name = "Renamed"
        appData.update(recipe)

        let showsRenamedRecipe = { sut.dataSource.snapshot().itemIdentifiers.contains { $0.recipe.name == "Renamed" } }
        try await waitUntil { showsRenamedRecipe() && selectedIndexPath != nil }
        #expect(showsRenamedRecipe())
        #expect(selectedIndexPath == recipeIndexPath)
    }

    /// adding a recipe presents the recipe editor full screen,
    /// dismissing it makes the list appear again which cleared the selection
    @Test func shownRecipeStaysSelectedAfterAFullScreenPresentation() async throws {
        try await show(horizontalSizeClass: .regular)
        try await waitUntil { recipeIndexPath != nil }
        sut.setShownRecipe(id: recipeId)
        #expect(selectedIndexPath == recipeIndexPath)

        let navigationController = UINavigationController(rootViewController: UIViewController())
        navigationController.modalPresentationStyle = .fullScreen
        await withCheckedContinuation { continuation in
            sut.present(navigationController, animated: false) { continuation.resume() }
        }
        await withCheckedContinuation { continuation in
            sut.dismiss(animated: false) { continuation.resume() }
        }

        #expect(selectedIndexPath == recipeIndexPath)
    }

    /// cancelling a new recipe deletes it while another recipe is shown
    @Test func shownRecipeStaysSelectedAfterAnotherRecipeWasDeleted() async throws {
        var newRecipe = Recipe(name: "New", number: 2)
        appData.insert(&newRecipe)
        let newRecipeId = try #require(newRecipe.id)

        try await show(horizontalSizeClass: .regular)
        try await waitUntil { recipeIndexPath != nil && sut.dataSource.indexPath(forRecipeId: newRecipeId) != nil }
        sut.setShownRecipe(id: recipeId)

        appData.delete(newRecipe)

        let showsNewRecipe = { sut.dataSource.indexPath(forRecipeId: newRecipeId) != nil }
        try await waitUntil { !showsNewRecipe() }
        // the notification about the deletion is handled asynchronously on the main queue
        await HostSceneTests.drainMainQueue()
        #expect(!showsNewRecipe())
        #expect(sut.shownRecipeId == recipeId)
        #expect(selectedIndexPath == recipeIndexPath)
    }

    /// the ids are only unique in one database, e.g. every test's database has a recipe with this id
    @Test func shownRecipeStaysSelectedAfterARecipeOfAnotherDatabaseWasDeleted() async throws {
        let otherAppData = try BackAppData(DatabaseQueue())
        var recipeWithSameId = Recipe(name: "Other database", number: 0)
        otherAppData.insert(&recipeWithSameId)
        #expect(recipeWithSameId.id == recipeId)

        try await show(horizontalSizeClass: .regular)
        try await waitUntil { recipeIndexPath != nil }
        sut.setShownRecipe(id: recipeId)

        otherAppData.delete(recipeWithSameId)

        // the notification about the deletion is handled asynchronously on the main queue
        await HostSceneTests.drainMainQueue()
        #expect(sut.shownRecipeId == recipeId)
        #expect(selectedIndexPath == recipeIndexPath)
    }

    @Test func noRowIsSelectedAfterTheShownRecipeWasDeleted() async throws {
        try await show(horizontalSizeClass: .regular)
        try await waitUntil { recipeIndexPath != nil }
        sut.setShownRecipe(id: recipeId)
        let recipe = try #require(appData.record(with: recipeId, of: Recipe.self))

        appData.delete(recipe)

        try await waitUntil { sut.shownRecipeId == nil }
        #expect(sut.shownRecipeId == nil)
        #expect(selectedIndexPath == nil)
    }

    @Test func noRowIsSelectedWhenNoRecipeIsShown() async throws {
        try await show(horizontalSizeClass: .regular)
        try await waitUntil { recipeIndexPath != nil }
        sut.setShownRecipe(id: recipeId)
        #expect(selectedIndexPath != nil)

        sut.setShownRecipe(id: nil)

        #expect(sut.shownRecipeId == nil)
        #expect(selectedIndexPath == nil)
    }

    @Test func noRowIsSelectedInACollapsedSplitView() async throws {
        try await show(horizontalSizeClass: .compact)
        try await waitUntil { recipeIndexPath != nil }

        sut.setShownRecipe(id: recipeId)

        #expect(recipeIndexPath != nil)
        #expect(selectedIndexPath == nil)
    }
}
