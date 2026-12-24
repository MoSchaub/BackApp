// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  BackAppData+JsonDecoding.swift
//  
//
//  Created by Moritz Schaub on 27.12.20.
//

import SwiftyJSON
import Foundation
import GRDB
import BakingRecipeFoundation
import BakingRecipeStrings

///Notifications for triggering events in the ui
public extension Notification.Name {
    static let homeNavBarShouldReload = Self.init(rawValue: "homeNavBarShouldReload")
    /// posted on the main queue when an import finished; `object` is the opened url,
    /// the alert's text is in `userInfo` under `BackAppData.AlertUserInfoKey.title` and `.message`
    static let alertShouldBePresented = Self.init(rawValue: "alertShouldBePresented")
    /// the object is the `BackAppData.database` whose recipe is no longer shown, the id of a deleted recipe is in `userInfo`
    /// under `BackAppData.DeletedRecipeUserInfoKey.id`; without an id the shown recipe is closed whichever it is
    static let homeShouldPopSplitVC = Self.init("homeShouldPopSplitVC")
}

public extension BackAppData {
    /// identifies the database this value uses, e.g. as the object of notifications about its recipes
    var database: AnyObject { dbWriter }

    /// key of the `userInfo` of `.homeShouldPopSplitVC`
    enum DeletedRecipeUserInfoKey {
        /// the id of the deleted recipe, a `RecordID`
        case id
    }

    /// keys of the `userInfo` of `.alertShouldBePresented`, both values are `String`s
    enum AlertUserInfoKey {
        /// the title of the alert
        public static let title = "alertTitle"
        /// the message of the alert
        public static let message = "alertMessage"
    }
}

extension BackAppData {
    /// Runs the imports of `open(_:)` one after another, e.g. the example recipes on first launch,
    /// so their outcomes and notifications can't interleave.
    static let importQueue = DispatchQueue(label: "BackAppData.import", qos: .utility)

    /// Posts a notification on the main queue: right away when already on main, otherwise asynchronously.
    /// - Note: Never call this inside a `dbWriter.write`/`read` closure: observers may access the database.
    static func postOnMain(_ name: Notification.Name, object: Any? = nil, userInfo: [AnyHashable: Any]? = nil) {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: name, object: object, userInfo: userInfo)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: name, object: object, userInfo: userInfo)
            }
        }
    }
}

public extension BackAppData {
    
    /// opens the data at a specified url and tries to import it as a recipe
    ///
    /// Imports run one after another on a serial background queue.
    /// Always posts `.alertShouldBePresented` on the main queue (with `url` as the object and the alert's
    /// title and message in `userInfo`, see `AlertUserInfoKey`) so the user learns whether the import worked,
    /// including when the file could not be read.
    /// - Parameter completion: called on the main queue after the notifications were posted
    func open(_ url: URL, completion: (() -> Void)? = nil) {
        open(url, ids: .random, completion: completion)
    }

    internal func open(_ url: URL, ids: ImportedRecordIDs, completion: (() -> Void)? = nil) {
        BackAppData.importQueue.async {
            let title: String
            let message: String
            if let loadedData = url.loadData().data { //gets the data from the file at url
                if let importedCount = self.importData(loadedData, ids: ids) { //import the data into the internal database
                    // 0 if the recipes couldn't be saved, e.g. because the device is full
                    title = importedCount > 0 ? Strings.success : Strings.Alert_Error
                    message = Strings.recipesImported(importedCount)
                } else {
                    title = Strings.Alert_Error
                    message = Strings.importFileContainsNoRecipes
                }
            } else {
                title = Strings.Alert_Error
                message = Strings.importFileUnreadable
            }

            DispatchQueue.main.async {
                // reload the navbar since the recipes changed
                NotificationCenter.default.post(name: .homeNavBarShouldReload, object: nil)

                // present the alert when it is done
                NotificationCenter.default.post(name: .alertShouldBePresented, object: url, userInfo: [
                    AlertUserInfoKey.title: title,
                    AlertUserInfoKey.message: message
                ])
                completion?()
            }
        }
    }
    
    /// imports data containing recipes into the database
    ///
    /// All recipes of the file are imported in one write transaction: other connections and
    /// observations never see a partly imported recipe, and if anything fails nothing is imported.
    /// Posts `.recipesChanged` on the main queue after the transaction.
    /// - Returns: the number of imported recipes (0 if writing failed), or nil if the data is not a recipe file
    @discardableResult
    func importData(_ data: Data) -> Int? {
        importData(data, ids: .random)
    }

    /// - Parameter ids: the ids the imported records get. Recipes whose id already exists are not imported again.
    internal func importData(_ data: Data, ids: ImportedRecordIDs) -> Int? {
        //make json from data and ensure it contains the coding keys
        guard let json = try? JSON(data: data), let recipesJson = json[CodingKeys.recipes.rawValue].array else {
            return nil
        }
        do {
            try dbWriter.write { db in
                for (index, recipeJson) in recipesJson.enumerated() {
                    let recipeIDs = ids.child(in: .recipes, at: index)
                    guard try !Recipe.exists(db, id: recipeIDs.id) else { continue }
                    try self.decodeAndImportRecipe(from: recipeJson, ids: recipeIDs, db: db) //decode and import
                }
            }
        } catch {
            print("importing the recipes failed: \(error.localizedDescription)")
            return 0
        }
        BackAppData.postOnMain(.recipesChanged)
        return recipesJson.count
    }
    
    private func decodeAndImportRecipe(from json: JSON, ids: ImportedRecordIDs, db: Database) throws {
        
        var recipe = Recipe(number: 0)
        recipe.id = ids.id
        
        recipe.name = json[CodingKeys.name.rawValue].stringValue
        
        if let info = json[CodingKeys.info.rawValue].string {
            recipe.info = info
        }
        
        let difficultyNumber = json[CodingKeys.difficulty.rawValue].intValue
        recipe.difficulty = Difficulty(rawValue: difficultyNumber) ?? .easy
        
        // keep the default of one piece if the quantity is missing (exports leave it out when it isn't set) or 0
        if let times = json[CodingKeys.times.rawValue].importableDouble(in: 0.001...1_000_000) {
            recipe.times = Decimal(times)
        }
        
        recipe.number = json[CodingKeys.number.rawValue].intValue
        
        //add the recipe
        try recipe.insert(db)
        let recipeId = recipe.id

        if let imageString = json[CodingKeys.imageData.rawValue].string, !imageString.isEmpty,
           let imageData = Data(base64Encoded: imageString) {
            try RecipeImage(recipeId: recipeId, imageData: imageData).insert(db)
        }

        if let stepsJson = json[CodingKeys.steps.rawValue].array {
            //decode and import the steps
            for (index, stepJson) in stepsJson.enumerated() {
                try self.decodeAndImportStep(from: stepJson, ids: ids.child(in: .steps, at: index), with: recipeId, and: nil, db: db)
            }
        }
    }
    
    private func decodeAndImportStep(from json: JSON, ids: ImportedRecordIDs, with recipeId: RecordID, and superstepId: RecordID?, db: Database) throws {

        var step = Step(recipeId: recipeId, number: 0)
        step.id = ids.id

        step.superStepId = superstepId

        step.name = json[CodingKeys.name.rawValue].stringValue
        
        step.duration = json[CodingKeys.duration.rawValue].importableDouble(in: 0...JSON.maximumDuration) ?? 0
        
        step.number = json[CodingKeys.number.rawValue].intValue
        
        if let temperature = json[CodingKeys.temperature.rawValue].importableDouble(in: JSON.temperatureRange) {
            step.temperature = temperature
        }
        
        if let notes = json[CodingKeys.notes.rawValue].string {
            step.notes = notes
        }
        
        //insert into the database
        try step.insert(db)
        let stepId = step.id

        //substeps
        if let substepsJson = json[CodingKeys.substeps.rawValue].array {

            //do the same thing to the substeps
            for (index, substepJson) in substepsJson.enumerated() {
                try decodeAndImportStep(from: substepJson, ids: ids.child(in: .substeps, at: index), with: recipeId, and: stepId, db: db)
            }
        }
        //ingredients
        if let ingredientsJson = json[CodingKeys.ingredients.rawValue].array {

            //import the ingredients used in this step
            for (index, ingredientJson) in ingredientsJson.enumerated() {
                var ingredient = decodeAndImportIngredient(from: ingredientJson, with: stepId)
                ingredient.id = ids.child(in: .ingredients, at: index).id
                try ingredient.insert(db)
            }
        }
    }
    
    private func decodeAndImportIngredient(from json: JSON, with stepId: RecordID) -> Ingredient {
        
        var ingredient = Ingredient(stepId: stepId, number: 0)
        
        ingredient.name = json[CodingKeys.name.rawValue].stringValue
        
        ingredient.mass = json[CodingKeys.mass.rawValue].doubleValue
        
        ingredient.number = json[CodingKeys.number.rawValue].intValue
        
        if let temperature = json[CodingKeys.temperature.rawValue].importableDouble(in: JSON.temperatureRange) {
            ingredient.temperature = temperature
        }
        
        let typeDouble = json[CodingKeys.type.rawValue].doubleValue
        ingredient.type = Ingredient.Style(rawValue: typeDouble) ?? .other
        
        return ingredient
    }
    
}

/// Gives the records of a recipe file their ids.
struct ImportedRecordIDs {

    /// where the record is in the file, or nil if it gets a random id
    private let path: String?

    /// new ids, so importing a file twice adds its recipes twice
    static let random = ImportedRecordIDs(path: nil)

    /// Always the same ids for the records of a bundled example file. Every device imports the examples itself,
    /// and iCloud sync would show them once per device otherwise.
    static func fixed(for url: URL) -> ImportedRecordIDs {
        // the name has the example's number and language, e.g. "1en"
        ImportedRecordIDs(path: url.deletingPathExtension().lastPathComponent)
    }

    /// the ids for the record at `index` in a list of this record
    func child(in list: BackAppData.CodingKeys, at index: Int) -> ImportedRecordIDs {
        ImportedRecordIDs(path: path.map { RecordPath.child(of: $0, in: list.rawValue, at: index) })
    }

    /// the id of this record; a new one every time if the ids are random
    var id: RecordID {
        path.map(RecordID.init(name:)) ?? RecordID()
    }
}

private extension JSON {
    /// one year in seconds
    static let maximumDuration: Double = 366 * 24 * 60 * 60

    /// from absolute zero to hotter than any oven, in celsius
    static let temperatureRange: ClosedRange<Double> = -273...1000

    /// The number if it is in the range, otherwise nil.
    ///
    /// Files can contain any number, but numbers far out of range crash the app when they are
    /// converted to `Int` or stored as `Decimal`, also on every later launch since they are saved.
    func importableDouble(in range: ClosedRange<Double>) -> Double? {
        // some files have numbers written as text
        guard let value = double ?? string.flatMap(Double.init), range.contains(value) else { return nil }
        return value
    }
}
