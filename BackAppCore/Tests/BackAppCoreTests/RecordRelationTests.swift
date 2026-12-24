// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import BakingRecipeFoundation
import Combine
import Foundation
import GRDB
import Testing
@testable import BackAppCore

@Suite("Substeps, images and the ids of imported recipes")
struct RecordRelationTests {

    let appData = BackAppData.empty()

    private func addStep(_ name: String, to recipe: Recipe, superStep: Step? = nil, number: Int) -> Step {
        var step = Step(name: name, recipeId: recipe.id, number: number)
        step.superStepId = superStep?.id
        appData.insert(&step)
        return step
    }

    // MARK: Substeps

    @Test("Deleting a step keeps its substeps and theirs, but not its ingredients")
    func deletingASuperStep() throws {
        let recipe = try appData.addBlankRecipe()
        let main = addStep("main", to: recipe, number: 0)
        let sub = addStep("sub", to: recipe, superStep: main, number: 1)
        let subsub = addStep("subsub", to: recipe, superStep: sub, number: 2)
        var ingredient = Ingredient(stepId: main.id, name: "Mehl", number: 0)
        appData.insert(&ingredient)
        #expect(appData.isSubstep(sub))

        appData.delete(main)

        #expect(appData.notSubsteps(for: recipe.id).map(\.name) == ["sub"])
        #expect(appData.record(with: sub.id, of: Step.self)?.superStepId == nil)
        #expect(appData.record(with: subsub.id, of: Step.self)?.superStepId == sub.id)
        #expect(appData.allIngredients.isEmpty)
    }

    @Test("A step with an unknown superstep can be moved like any other")
    func movingAStepWithAnUnknownSuperStep() throws {
        let recipe = try appData.addBlankRecipe()
        _ = addStep("first", to: recipe, number: 0)
        var orphan = addStep("orphan", to: recipe, number: 1)
        orphan.superStepId = RecordID()
        appData.update(orphan)
        #expect(!appData.isSubstep(orphan))

        appData.moveStep(with: recipe.id, from: 1, to: 0)

        #expect(appData.reorderedSteps(for: recipe.id).map(\.name) == ["orphan", "first"])
    }

    @Test("A step of a deleted recipe isn't inserted")
    func insertingWithoutAParent() {
        var step = Step(recipeId: RecordID(), number: 0)
        #expect(appData.insert(&step) == false)
        #expect(appData.allSteps.isEmpty)
    }

    // MARK: Images

    @Test("An image can be set, replaced and removed, and is no input of a blank recipe once removed")
    func images() throws {
        let recipe = try appData.addBlankRecipe()
        #expect(appData.imageData(for: recipe.id) == nil)

        #expect(appData.setImageData(Data([1]), for: recipe.id))
        #expect(appData.setImageData(Data([2]), for: recipe.id))
        #expect(appData.imageData(for: recipe.id) == Data([2]))
        #expect(!appData.isBlankRecipe(id: recipe.id))

        #expect(appData.setImageData(nil, for: recipe.id))
        #expect(appData.imageData(for: recipe.id) == nil)
        #expect(appData.isBlankRecipe(id: recipe.id))
        #expect(appData.setImageData(Data([1]), for: RecordID()) == false)
    }

    @Test("The recipe list shows the images and updates when only an image changes")
    @MainActor
    func recipeListImages() async throws {
        let recipe = try appData.addBlankRecipe()
        _ = addStep("one", to: recipe, number: 0)
        _ = addStep("two", to: recipe, number: 1)
        _ = try appData.addBlankRecipe()
        appData.setImageData(Data([1]), for: recipe.id)

        // immediate: the first value arrives synchronously
        var lists = [[BackAppData.RecipeListItem]]()
        let subscription = appData.recipeListPublisher.sink(receiveCompletion: { _ in }, receiveValue: { lists.append($0) })
        defer { subscription.cancel() }
        #expect(lists.first?.map(\.recipeImage?.imageData) == [Data([1]), nil])
        #expect(lists.first?.map(\.stepCount) == [2, 0])

        appData.setImageData(Data([2]), for: recipe.id)
        let deadline = Date().addingTimeInterval(5)
        while lists.count < 2, Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(lists.last?.map(\.recipeImage?.imageData) == [Data([2]), nil])
    }

    // MARK: Import and export

    private static let file = Data("""
        {"recipes": [
            {"name": "Bread", "imageData": "3q2+7w==", "steps": [
                {"name": "Dough", "number": 0, "ingredients": [{"name": "Flour", "mass": 500, "number": 0}, {"name": "Salt", "mass": 5, "number": 1}],
                 "substeps": [{"name": "Starter", "ingredients": [{"name": "Rye", "mass": 50}]}]},
                {"name": "Bake", "number": 1}
            ]},
            {"name": "Rolls"}
        ]}
        """.utf8)

    private func allIds(in appData: BackAppData) -> Set<RecordID> {
        Set(appData.allRecipes.map(\.id) + appData.allSteps.map(\.id) + appData.allIngredients.map(\.id))
    }

    @Test("Example recipes have the same ids on every device and are not imported twice")
    func fixedIds() throws {
        let ids = ImportedRecordIDs.fixed(for: URL(fileURLWithPath: "/1en.bakingAppRecipe"))
        let otherDevice = BackAppData.empty()
        appData.importData(Self.file, ids: ids)
        otherDevice.importData(Self.file, ids: ids)

        #expect(allIds(in: appData).count == 8, "2 recipes, 3 steps and 3 ingredients")
        #expect(allIds(in: appData) == allIds(in: otherDevice))

        appData.importData(Self.file, ids: ids)
        #expect(appData.allRecipes.count == 2)

        // another example has other ids
        appData.importData(Self.file, ids: .fixed(for: URL(fileURLWithPath: "/2en.bakingAppRecipe")))
        #expect(allIds(in: appData).count == 16)
    }

    @Test("Importing a file twice adds its recipes twice")
    func randomIds() {
        appData.importData(Self.file)
        appData.importData(Self.file)
        #expect(appData.allRecipes.count == 4)
        #expect(allIds(in: appData).count == 16)
    }

    @Test("The image survives export and import, and the file has no ids")
    func exportWithImage() throws {
        appData.importData(Self.file)
        let bread = try #require(appData.allRecipes.first { $0.name == "Bread" })
        let deleted = Recipe(name: "Deleted", number: 0)
        let url = try #require(appData.exportRecipesToFile(recipes: [bread, deleted]))
        let data = try Data(contentsOf: url)
        #expect(!String(decoding: data, as: UTF8.self).contains(bread.id.uuidString))

        let other = BackAppData.empty()
        #expect(other.importData(data) == 1, "a recipe that isn't stored is left out")
        let imported = try #require(other.allRecipes.first)
        #expect(other.imageData(for: imported.id) == Data([0xDE, 0xAD, 0xBE, 0xEF]))
    }
}
