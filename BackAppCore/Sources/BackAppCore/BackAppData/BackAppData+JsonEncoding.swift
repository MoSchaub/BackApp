// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  BackAppData+JsonEncoding.swift
//  
//
//  Created by Moritz Schaub on 27.12.20.
//

import Foundation
import BakingRecipeFoundation
import SwiftyJSON

public extension BackAppData {
    
    //the keys used in the json de- and encoding
    internal enum CodingKeys: String {
        case recipes
        case name
        case info
        case times
        case difficulty
        case imageData
        case steps
        case duration
        case temperature
        case notes
        case substeps
        case ingredients
        case mass
        case type
        case number
        case minDuration
        case maxDuration
    }
    
    ///exports all recipes to a file
    /// - Returns: the url the file is written to, nil if it couldn't be written
    func exportAllRecipesToFile() -> URL? {
        return exportRecipesToFile(recipes: self.allRecipes)
    }
    
    //encodes recipes with its steps and ingredients to a .bakingAppRecipeFile
    /// - Returns: the url the file is written to, nil if it couldn't be written, e.g. when the device is full
    func exportRecipesToFile(recipes: [Recipe]) -> URL? {
        let url = FileManager.default.documentsDirectory.appendingPathComponent("exportedRecipes.bakingAppRecipe")
        
        do {
            let data = try exportData(for: recipes)
            try data.write(to: url)
            return url
        } catch {
            print("exporting the recipes failed: \(error.localizedDescription)")
            return nil
        }
    }
    
    /// the contents of a .bakingAppRecipe file with the given recipes
    internal func exportData(for recipes: [Recipe]) throws -> Data {
        // a recipe without an id isn't in the database (anymore), there is nothing to export
        let recipesJSON = recipes.compactMap(\.id).map { encodeRecipeToJson(with: $0) }
        
        let json: JSON = [
            CodingKeys.recipes.rawValue:recipesJSON
        ]
        
        return try json.rawData(options: .sortedKeys)
        }
    }

    private func encodeRecipeToJson(with id: Int64) -> JSON {
        guard let recipe = record(with: id, of: Recipe.self) else {
            return JSON()
        }
        
        let steps = self.notSubsteps(for: id).map { encodeStepToJson(with: $0.id!)}
        
        var json: JSON = [
            CodingKeys.name.rawValue:recipe.name,
            CodingKeys.difficulty.rawValue:recipe.difficulty.rawValue,
            CodingKeys.steps.rawValue:steps,
            CodingKeys.number.rawValue:recipe.number
        ]
        
        if recipe.info != "" {
            json[CodingKeys.info.rawValue].string = recipe.info
        }
        if let times = recipe.times {
            json[CodingKeys.times.rawValue].double = (times as NSDecimalNumber).doubleValue
        }
        if let imageData = recipe.imageData {
            json[CodingKeys.imageData.rawValue].string = imageData.base64EncodedString()
        }
        
        return json
    }
    
    private func encodeStepToJson(with id: Int64) -> JSON {
        
        guard let step = record(with: id, of: Step.self) else {
            return JSON()
        }
        
        let ingredients = self.ingredients(with: step.id!).map { encodeIngredientToJson(with: $0.id!) }
        let substeps = self.sortedSubsteps(for: step.id!).map { encodeStepToJson(with: $0.id!) }
        
        
        var json: JSON = [
            CodingKeys.name.rawValue:step.name,
            CodingKeys.duration.rawValue:step.duration,
            CodingKeys.ingredients.rawValue: ingredients,
            CodingKeys.substeps.rawValue: substeps,
            CodingKeys.number.rawValue: step.number
        ]
        
        if let temperature = step.temperature {
            json[CodingKeys.temperature.rawValue].double = temperature
        }
        if step.notes != "" {
            json[CodingKeys.notes.rawValue].string = step.notes
        }
        if let durationRange = step.durationRange {
            json[CodingKeys.minDuration.rawValue].double = durationRange.lowerBound
            json[CodingKeys.maxDuration.rawValue].double = durationRange.upperBound
        }
        
        return json
    }
    
    private func encodeIngredientToJson(with id: Int64) -> JSON {

        guard let ingredient = record(with: id, of: Ingredient.self) else {
            return JSON()
        }
        
        var json: JSON = [
            CodingKeys.name.rawValue:ingredient.name,
            CodingKeys.mass.rawValue:ingredient.mass,
            CodingKeys.type.rawValue:ingredient.type.rawValue,
            CodingKeys.number.rawValue:ingredient.number
        ]
        
        if let temperature = ingredient.temperature {
            json[CodingKeys.temperature.rawValue].double = temperature
        }
        
        return json
    }
    
}
