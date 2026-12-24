// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import GRDB
import Testing
@testable import Back_App
@preconcurrency @testable import BackAppCore
import BakingRecipeFoundation
import BakingRecipeUIFoundation

@MainActor // UIKit
struct RecipeDetailViewTest {
    
    var sut: RecipeDetailViewController!
    
    init() async throws {
        self.sut = try setUpSut()

        // the screen reads the recipe in the background, its sections appear a moment after it was created
        try await HostSceneTests.waitUntil { [sut] in sut!.tableView.numberOfSections != 0 }
    }
    
    func setUpSut() throws -> RecipeDetailViewController? {
        // its own database: other tests reset the shared one while this screen reads the recipe
        let appData = try BackAppData(DatabaseQueue())
        var (recipe, stepIngredients) = Recipe.example
        appData.insert(&recipe)
        for var (step, ingredients) in stepIngredients {
            appData.insert(&step)
            for var ingredient in ingredients { appData.insert(&ingredient) }
        }
        let recipeId = recipe.id
        let editVC = EditRecipeViewController(recipeId: recipeId, appData: appData)
        return RecipeDetailViewController(recipeId: recipeId, editVC: editVC, recipeName: recipe.name)
    }

    @Test func testTableViewIsNotNill() throws {
        #expect(sut.tableView != nil)
    }
    
    @Test func testNumberOfRowsInSection() throws {
        // asking for the rows of a section that doesn't exist throws an exception that ends the whole test run
        try #require(sut.tableView.numberOfSections == 3, "TableView should have 3 sections after initial data is loaded.")
        #expect(sut.tableView.numberOfRows(inSection: 0) == 4, "TableView should have 1 row after initial data is loaded.")
        #expect(sut.tableView.numberOfRows(inSection: 1) == 2, "TableView should have 2 rows after initial data is loaded.")
        #expect(sut.tableView.numberOfRows(inSection: 2) == 0, "TableView should have 1 row after initial data is loaded.")
    }
    
    @Test func testInfoStrip() throws {
        let indexPath = IndexPath(row: 2, section: 0)
        // asking the data source for a row it doesn't have throws an exception that ends the whole test run
        try #require(sut.dataSource.itemIdentifier(for: indexPath) is InfoStripItem)
        let cell = try #require(sut.dataSource.tableView(sut.tableView, cellForRowAt: indexPath) as? InfoStripCell)
        
        let hstack = try #require(cell.subviews[0].subviews[safe: 1] )
        let vstack = try #require(hstack.subviews[safe: 0])
        let label = try #require(vstack.subviews[safe: 0] as? UILabel)
        #expect((label.text ?? "").contains("20 "))
    }

}
