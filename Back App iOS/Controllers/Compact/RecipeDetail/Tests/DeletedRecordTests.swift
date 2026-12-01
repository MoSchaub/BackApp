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

/// A screen can stay visible while its step or recipe is deleted, e.g. when a discarded new step or recipe
/// is removed, or a recipe is deleted in the list beside it in the split view. It mustn't crash then,
/// like the step screen did in 1.3 when it set its title.
///
/// Uses its own in-memory database and deletes the rows directly: deleting a recipe through `BackAppData`
/// posts `homeShouldPopSplitVC` with its id, which would reach the lists of other tests.
@MainActor
struct DeletedRecordTests {

    let appData: BackAppData
    let recipeId: Int64
    let stepId: Int64
    let window: UIWindow

    init() throws {
        appData = try BackAppData(DatabaseQueue())

        var recipe = Recipe(name: "Rolls", number: 0)
        appData.insert(&recipe)
        recipeId = try #require(recipe.id)

        var step = Step(name: "Main dough", recipeId: recipeId, number: 0)
        appData.insert(&step)
        stepId = try #require(step.id)
        var ingredient = Ingredient(stepId: stepId, name: "Flour", amount: 500, type: .flour, number: 0)
        appData.insert(&ingredient)

        window = UIWindow(frame: UIScreen.main.bounds)
    }

    private func show(_ viewController: UIViewController) {
        window.rootViewController = UINavigationController(rootViewController: viewController)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
    }

    /// runs the work the screens queued on the main queue, e.g. setting the title
    private func drainMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    private func deleteRecipe() throws {
        // the steps and ingredients are deleted with it
        _ = try appData.dbWriter.write { db in try Recipe.deleteOne(db, key: recipeId) }
        #expect(appData.record(with: stepId, of: Step.self) == nil)
    }

    @Test func stepScreenKeepsShowingADeletedStep() async throws {
        let sut = StepDetailViewController(stepId: stepId, appData: appData)
        show(sut)

        try deleteRecipe()
        sut.updateNavBarTitle()
        sut.updateDataSource(animated: false)
        await drainMainQueue()

        #expect(sut.title == "Main dough")
        #expect(sut.tableView.numberOfSections > 0)
    }

    @Test func stepScreenIgnoresChangesToADeletedStep() async throws {
        let sut = StepDetailViewController(stepId: stepId, appData: appData)
        show(sut)

        try deleteRecipe()
        // like the temperature picker reporting a change after the step was deleted
        let temperaturePicker = TempPickerCell(style: .default, reuseIdentifier: nil)
        temperaturePicker.id = "rt"
        sut.tempPickerCell(temperaturePicker, didChangeValue: 30)
        await drainMainQueue()

        #expect(appData.record(with: stepId, of: Step.self) == nil)
    }

    @Test func editScreenShowsTheStepsHeaderOfADeletedRecipe() async throws {
        let sut = EditRecipeViewController(recipeId: recipeId, appData: appData)
        show(sut)

        try deleteRecipe()
        let stepsSection = try #require(RecipeDetailSection.allCases.firstIndex(of: .steps))
        _ = sut.tableView(sut.tableView, viewForHeaderInSection: stepsSection)
        sut.updateDataSource(animated: false)
        await drainMainQueue()
    }

    @Test func recordBindingReturnsTheLastValueOfADeletedRecord() throws {
        let recipe = try #require(appData.record(with: recipeId, of: Recipe.self))
        let binding = try appData.recordBinding(for: recipe)
        #expect(binding.wrappedValue.name == "Rolls")

        try deleteRecipe()

        #expect(binding.wrappedValue.name == "Rolls")
        // a change to the deleted recipe isn't saved
        binding.wrappedValue.name = "Changed"
        #expect(appData.record(with: recipeId, of: Recipe.self) == nil)
    }
}
