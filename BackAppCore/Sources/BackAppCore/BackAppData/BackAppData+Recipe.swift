// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  BackAppData+Recipe.swift
//
//
//  Created by Moritz Schaub on 22.12.20.
//

import BakingRecipeFoundation
import BakingRecipeStrings
import NotificationCenter
import GRDB
import Combine

public extension Notification.Name {
    /// posted on the main queue when recipes were added or imported
    static let recipesChanged = Notification.Name.init(rawValue: "recipesChanged")
}

// Feeds the list of recipes
public extension BackAppData {
    /// one row of the recipe list: a recipe annotated with the number of its steps
    /// - Note: `Sendable` because values travel from the database observation
    ///   (`recipeListPublisher`) to the UI.
    struct RecipeListItem: Decodable, Hashable, FetchableRecord, Sendable {
        public let recipe: Recipe
        public let stepCount: Int
        /// the image shown in the row
        public let recipeImage: RecipeImage?

        // computed rather than stored: a mutable `static var` is shared
        // mutable state, which GRDB 7's concurrency checking rejects
        static var request: QueryInterfaceRequest<Recipe> {
            Recipe.annotated(with: Recipe.steps.count).including(optional: Recipe.recipeImage).orderedByNumber
        }
    }

    private func recipeList(db: Database) throws -> [RecipeListItem] {
        try RecipeListItem.fetchAll(db, RecipeListItem.request)
    }

    /// the recipe list, delivered on the main queue
    /// - Note: Uses `.immediate` scheduling, which delivers the first value synchronously on subscription
    ///   and requires subscribing on the main queue, so get and subscribe to it on main only.
    var recipeListPublisher: DatabasePublishers.Value<[RecipeListItem]> {
        dispatchPrecondition(condition: .onQueue(.main))
        return ValueObservation
            .tracking { db in
                try self.recipeList(db: db)
            }
            .publisher(in: dbWriter, scheduling: .immediate)
    }

    struct RecipeDetailItem: Decodable, FetchableRecord {
        public var recipe: Recipe
        public var imageData: Data?
        public var stepItems: [StepItem]
        public var infoStripItem: InfoStripItem
        public var timesText: String
    }

    internal func recipeInfo(recipeId: RecordID, db: Database) throws -> RecipeDetailItem? {
        guard let recipe = try Recipe.fetchOne(db, id: recipeId) else {
            return nil
        }

        let imageData = try RecipeImage.fetchOne(db, key: recipeId)?.imageData

        let stepsItems = try recipe.stepItems(db: db)

        let infoStripItem = try recipe.infoStripItem(db: db)

        let timesText = try recipe.timesTextWithIndivialMass(with: recipe.totalAmount(db: db))
        return RecipeDetailItem.init(recipe: recipe, imageData: imageData, stepItems: stepsItems, infoStripItem: infoStripItem, timesText: timesText)
    }

    /// the recipe's detail screen content, read in the background and delivered on the main queue
    ///
    /// Reading it on the main thread when the screen opens took about 100 ms for a big recipe, which delayed
    /// the screen's appearance; in the background the screen opens right away and its rows follow a moment later.
    func recipeInfoPublisher(for recipeId: RecordID) -> DatabasePublishers.Value<RecipeDetailItem?> {
        ValueObservation
            .tracking { db in
                try self.recipeInfo(recipeId: recipeId, db: db)
            }
            .publisher(in: dbWriter, scheduling: .async(onQueue: .main))
    }
}

// MARK: - Recipes
public extension BackAppData {
    
    /// all Recipes in the database
    var allRecipes: [Recipe] {
        (try? self.databaseReader.read { db in
            try? Recipe.all().orderedByNumber.fetchAll(db)
        }) ?? []
    }
    
    func moveRecipe(from source: Int, to destination: Int) {
        self.moveRecord(in: allRecipes.filter{ !$0.isFavorite }, from: source, to: destination)
    }

    /// creates new blank recipe generates a new number inserts it and returns the inserted recipe
    func addBlankRecipe() throws -> Recipe {
        try self.dbWriter.write { db in
            let newNumber = try Recipe.all().fetchCount(db)
            var newRecipe = Recipe(number: newNumber)
            try newRecipe.insert(db)
            return newRecipe
        }
    }

    /// whether the recipe still looks like it did after `addBlankRecipe()`: no name, info, image or steps,
    /// and the default quantity, difficulty and settings. False if the recipe doesn't exist.
    func isBlankRecipe(id recipeId: RecordID) -> Bool {
        guard let recipe = record(with: recipeId, of: Recipe.self) else { return false }
        let blank = Recipe(number: recipe.number)
        return recipe.name.isEmpty
            && recipe.info.isEmpty
            && imageData(for: recipeId) == nil
            && recipe.times == blank.times
            && recipe.difficulty == blank.difficulty
            && recipe.inverted == blank.inverted
            && recipe.isFavorite == blank.isFavorite
            && steps(with: recipeId).isEmpty
    }
}

// MARK: - Images
public extension BackAppData {

    /// the image of a recipe, or nil if it has none
    func imageData(for recipeId: RecordID) -> Data? {
        try? databaseReader.read { db in
            try RecipeImage.fetchOne(db, key: recipeId)?.imageData
        }
    }

    /// Changes the image of a recipe, or removes it if `imageData` is nil.
    /// - Returns: whether it was saved; false e.g. if the recipe was deleted
    @discardableResult
    func setImageData(_ imageData: Data?, for recipeId: RecordID) -> Bool {
        do {
            try dbWriter.write { db in
                if let imageData {
                    try RecipeImage(recipeId: recipeId, imageData: imageData).save(db)
                } else {
                    _ = try RecipeImage.deleteOne(db, key: recipeId)
                }
            }
            return true
        } catch {
            print(error.localizedDescription)
            return false
        }
    }
}

//MARK: - Recipe Properties
public extension BackAppData {
    
    ///func to reduce code
    private func findRecipeAndReturnAttribute<T>(for recipeId: RecordID, failValue: T, successCompletion: ((Recipe) -> T) ) -> T {
        // fetch only this recipe instead of all recipes
        guard let recipe = self.record(with: recipeId, of: Recipe.self) else {
            return failValue
        }
        
        return successCompletion(recipe)
    }
    
    ///count of all ingredients used in the recipe
    func numberOfAllIngredients(for recipeId: RecordID) -> Int {
        (try? databaseReader.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT( DISTINCT INGREDIENT.ID) FROM INGREDIENT LEFT JOIN STEP ON INGREDIENT.STEPID = STEP.ID WHERE STEP.ID IN (SELECT STEP.ID FROM STEP WHERE STEP.RECIPEID = ?)", arguments: [recipeId])
        }) ?? 0
    }
    
    /// totalAmount of all ingredients in the recipe
    func totalAmount(for recipeId: RecordID) -> Double {
        // one read instead of one per step
        (try? databaseReader.read { db in
            try Recipe.fetchOne(db, id: recipeId)?.totalAmount(db: db)
        }) ?? 0
    }

    /// total formatted amount of all ingredients in a given recipe in gramms
    func totalFormattedAmount(for recipeId: RecordID) -> String {
        self.totalAmount(for: recipeId).formattedMass
    }
    
    /// dough Yield (waterSum/flourSum) * 100 + 100 for a given Recipe if locale == "de"
    private func totalDoughYield(for recipeId: RecordID) -> Double {
        
        var flourSum = 0.0
        _ = self.notSubsteps(for: recipeId).map { flourSum += self.flourMass(for: $0.id)}

        var waterSum = 0.0
        _ = self.notSubsteps(for: recipeId).map { waterSum += self.waterMass(for: $0.id)}

        guard flourSum != 0 else {
            return 0
        }

        if Bundle.main.preferredLocalizations.first! == "de" {
            return (waterSum/flourSum) * 100 + 100
        } else {
            return (waterSum/flourSum)
        }
    }

    /// dough Yield (waterSum/flourSum) for a given Recipe as a String shorted to 2 decimal points
    func formattedTotalDoughYield(for recipeId: RecordID) -> String {
        findRecipeAndReturnAttribute(for: recipeId, failValue: "") { recipe in
            (try? self.databaseReader.read { db in
                try recipe.formattedTotalDoughYield(db: db)
            }) ?? ""
        }
    }

    ///formatted total duration in hours
    func totalCompactFormattedDuration(for recipeId: RecordID) -> String {
        findRecipeAndReturnAttribute(for: recipeId, failValue: "") { recipe in
            return(recipe.totalDuration(reader: databaseReader)).compactForamttedDuration
        }
    }

    ///text for exporting
    func text(for recipeId: RecordID, roomTemp: Double, scaleFactor: Double, kneadingHeating: Double) -> String {
        findRecipeAndReturnAttribute(for: recipeId, failValue: "") { recipe in
            return recipe.text(roomTemp: roomTemp, scaleFactor: scaleFactor, kneadingHeating: kneadingHeating, reader: databaseReader)
        }
    }

    ///steps that are no substeps of any other step
    func notSubsteps(for recipeId: RecordID) -> [Step] {
        findRecipeAndReturnAttribute(for: recipeId, failValue: []) { recipe in
            recipe.notSubsteps(reader: databaseReader)
        }
    }

    func reorderedSteps(for recipeId: RecordID) -> [Step] {
        findRecipeAndReturnAttribute(for: recipeId, failValue: []) { recipe in
            recipe.reorderedSteps(reader: self.databaseReader)
        }
    }

    func formattedStartDate(for item: Step, with recipeId: RecordID) -> String {
        findRecipeAndReturnAttribute(for: recipeId, failValue: "") { recipe in
            recipe.formattedStartDate(for: item, reader: databaseReader)
        }
    }
}
