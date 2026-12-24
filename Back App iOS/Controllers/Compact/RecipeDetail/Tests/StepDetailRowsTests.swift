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

/// Ingredients and steps have their own ids in the database, so an ingredient and a substep of the same step
/// can have the same id. The step's screen shows both in one section, where every row needs its own id.
@MainActor
struct StepDetailRowsTests {

    let appData: BackAppData
    let stepId: Int64
    let sharedId: Int64 = 100
    let sut: StepDetailViewController
    let window: UIWindow

    init() throws {
        appData = try BackAppData(DatabaseQueue())

        var recipe = Recipe(name: "Rolls", number: 0)
        appData.insert(&recipe)
        let recipeId = try #require(recipe.id)

        var step = Step(name: "Main dough", recipeId: recipeId, number: 1)
        appData.insert(&step)
        stepId = try #require(step.id)

        var substep = Step(name: "Sourdough", recipeId: recipeId, number: 0)
        substep.id = sharedId
        substep.superStepId = stepId
        appData.insert(&substep)
        var ingredient = Ingredient(stepId: stepId, name: "Flour", amount: 500, type: .flour, number: 0)
        ingredient.id = sharedId
        appData.insert(&ingredient)

        sut = StepDetailViewController(stepId: stepId, appData: appData)
        window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UINavigationController(rootViewController: sut)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while condition() == false, Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    @Test func showsAnIngredientAndASubstepWithTheSameId() {
        // the substep, the ingredient and "add ingredient"
        #expect(sut.tableView.numberOfRows(inSection: StepDetailSection.ingredients.rawValue) == 3)
    }

    @Test func deletingTheIngredientKeepsTheSubstep() async throws {
        let dataSource = try #require(sut.tableView.dataSource)
        let ingredientRow = IndexPath(row: 1, section: StepDetailSection.ingredients.rawValue)
        dataSource.tableView?(sut.tableView, commit: .delete, forRowAt: ingredientRow)

        try await waitUntil { appData.record(with: sharedId, of: Ingredient.self) == nil }

        #expect(appData.record(with: sharedId, of: Ingredient.self) == nil)
        #expect(appData.record(with: sharedId, of: Step.self)?.superStepId == stepId)
    }

    @Test func removingTheSubstepKeepsTheIngredient() async throws {
        let dataSource = try #require(sut.tableView.dataSource)
        let substepRow = IndexPath(row: 0, section: StepDetailSection.ingredients.rawValue)
        dataSource.tableView?(sut.tableView, commit: .delete, forRowAt: substepRow)

        // the substep becomes a normal step
        try await waitUntil { appData.record(with: sharedId, of: Step.self)?.superStepId == nil }

        #expect(try #require(appData.record(with: sharedId, of: Step.self)).superStepId == nil)
        #expect(appData.record(with: sharedId, of: Ingredient.self) != nil)
    }
}
