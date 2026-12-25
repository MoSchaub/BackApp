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
        /// the id of the deleted recipe, an `Int64`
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
    /// Runs the imports of `open(_:)` one after another, e.g. when several files are opened at once,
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
    func open(_ url: URL) {
        BackAppData.importQueue.async {
            let title: String
            let message: String
            if let loadedData = url.loadData().data { //gets the data from the file at url
                if let importedCount = self.importData(loadedData) { //import the data into the internal database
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
        //make json from data and ensure it contains the coding keys
        guard let json = try? JSON(data: data), let recipesJson = json[CodingKeys.recipes.rawValue].array else {
            return nil
        }
        do {
            try dbWriter.write { db in
                for recipeJson in recipesJson {
                    try self.decodeAndImportRecipe(from: recipeJson, db: db) //decode and import
                }
            }
        } catch {
            print("importing the recipes failed: \(error.localizedDescription)")
            return 0
        }
        BackAppData.postOnMain(.recipesChanged)
        return recipesJson.count
    }
    
    private func decodeAndImportRecipe(from json: JSON, db: Database) throws {
        
        var recipe = Recipe(number: 0)
        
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
        
        let imageString = json[CodingKeys.imageData.rawValue].stringValue
        if imageString != "" {
            recipe.imageData = Data(base64Encoded: imageString)
        }
        
        recipe.number = json[CodingKeys.number.rawValue].intValue
        
        //add the recipe
        try recipe.insert(db)
        let recipeId = recipe.id!
        if let stepsJson = json[CodingKeys.steps.rawValue].array {
            //decode and import the steps
            for stepJson in stepsJson {
                try self.decodeAndImportStep(from: stepJson, with: recipeId, and: nil, db: db)
            }
        }
    }
    
    private func decodeAndImportStep(from json: JSON, with recipeId: Int64, and superstepId: Int64?, db: Database) throws {

        var step = Step(recipeId: recipeId, number: 0)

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

        // flexible duration. Files from older versions don't have these keys, so their steps keep a fixed duration.
        if let minDuration = json[CodingKeys.minDuration.rawValue].importableDouble(in: 0...JSON.maximumDuration), minDuration > 0 {
            step.minDuration = minDuration
        }
        if let maxDuration = json[CodingKeys.maxDuration.rawValue].importableDouble(in: 0...JSON.maximumDuration), maxDuration > 0 {
            step.maxDuration = maxDuration
        }
        
        //insert into the database
        try step.insert(db)
        let stepId = step.id!

        //substeps
        if let substepsJson = json[CodingKeys.substeps.rawValue].array {

            //do the same thing to the substeps
            for substepJson in substepsJson {
                try decodeAndImportStep(from: substepJson, with: recipeId, and: stepId, db: db)
            }
        }
        //ingredients
        if let ingredientsJson = json[CodingKeys.ingredients.rawValue].array {

            //import the ingredients used in this step
            for ingredientJson in ingredientsJson {
                var ingredient = decodeAndImportIngredient(from: ingredientJson, with: stepId)
                try ingredient.insert(db)
            }
        }
    }
    
    private func decodeAndImportIngredient(from json: JSON, with stepId: Int64) -> Ingredient {
        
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
