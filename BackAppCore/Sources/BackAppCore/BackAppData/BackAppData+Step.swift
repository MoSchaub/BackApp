// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  BackAppData+Step.swift
//  
//
//  Created by Moritz Schaub on 22.12.20.
//

import BakingRecipeFoundation
import Foundation
import GRDB

public extension BackAppData {
    
    ///all steps in the database
    var allSteps: [Step] {
        self.allRecords()
    }
    
    ///all steps in a recipe orderered by number
    func steps(with recipeId: RecordID) -> [Step] {
        (try? self.databaseReader.read { db in
            try? Step.all().orderedByNumber(with: recipeId).fetchAll(db)
        }) ?? []
    }
    
    /// steps which have ingredients or substeps for a given recipe minust the current stepId and the ones that are already a substep of the current step
    func stepsWithIngredientsOrSupersteps(in recipeId: RecordID, without stepId: RecordID) -> [Step] {
        
        return (try? databaseReader.read { db in
            try Step.fetchAll(db, sql: """
                SELECT DISTINCT Step.*
                FROM Step
                LEFT JOIN Ingredient ON Ingredient.stepId = Step.id
                LEFT JOIN Step AS sub ON sub.superStepId = Step.id
                WHERE Step.recipeId = ?
                  AND Step.id != ?
                  AND Step.id NOT IN (SELECT id FROM Step WHERE superStepId = ?)
                  AND (Ingredient.id IS NOT NULL OR sub.id IS NOT NULL)
                """, arguments: [recipeId, stepId, stepId])
        }) ?? []
    }
    
    /// whether the step is a substep of another step of its recipe
    /// - NOTE: A step whose superstep doesn't exist isn't, see `filterNotSubsteps(with:)`.
    func isSubstep(_ step: Step) -> Bool {
        guard let superStepId = step.superStepId else { return false }
        return record(with: superStepId, of: Step.self)?.recipeId == step.recipeId
    }

    /// moves a step like a row in the edit recipe table
    /// - Parameters:
    ///   - source: row of the moved step in `reorderedSteps(for:)`
    ///   - destination: row the step is dropped at in `reorderedSteps(for:)`
    /// - NOTE: The rows are the reordered steps (substeps directly before their superstep), not the steps
    /// sorted by their stored number. Only the order of the top-level steps can be changed by the user,
    /// substeps always stay with their superstep. Afterwards the numbers of all steps are stored in the
    /// displayed order, so the next move uses matching rows.
    /// - Parameter completion: called on the main queue once the new order is stored (or the move was rejected),
    /// so the table can be rebuilt from the database.
    /// - Note: The write is synchronous (a few UPDATEs in one transaction), so the new order is stored when this
    /// method returns and the next move or read already sees it. The completion is still dispatched to the main
    /// queue asynchronously: the caller is UITableView's `moveRowAt`, and reloading the table from inside it,
    /// before UIKit has finished the move, is not safe.
    func moveStep(with recipeId: RecordID, from source: Int, to destination: Int, completion: (() -> Void)? = nil) {
        do {
            try self.dbWriter.write { db in
                // read the rows in the same transaction, so they match the stored order
                guard let recipe = try Recipe.fetchOne(db, id: recipeId) else { return }
                var rows = try recipe.reoderedSteps(db: db)
                guard rows.indices.contains(source), rows.indices.contains(destination) else { return }

                rows.insert(rows.remove(at: source), at: destination)
                let topLevelSteps = Set(try recipe.notSubsteps(db: db).map(\.id))
                let topLevelStepIds = rows.map(\.id).filter(topLevelSteps.contains)

                for (number, id) in topLevelStepIds.enumerated() {
                    try Step.filter(key: id).updateAll(db, Step.Columns.number.set(to: number))
                }

                // group the substeps with their superstep again and store that order
                for (number, step) in try recipe.reoderedSteps(db: db).enumerated() {
                    try Step.filter(key: step.id).updateAll(db, Step.Columns.number.set(to: number))
                }
            }
        } catch {
            print(error.localizedDescription)
        }
        DispatchQueue.main.async { completion?() }
    }
    
}

//MARK: - Wrapper for Step attributes
public extension BackAppData {
    
    ///func to reduce code duplication
    private func findStepAndReturnAttribute<T>(for stepId: RecordID, failValue: T, successCompletion: ((Step) -> T) ) -> T {
        // fetch only this step instead of all steps
        guard let step = self.record(with: stepId, of: Step.self) else {
            return failValue
        }
        
        return successCompletion(step)
    }
    
    /// substeps of a step sorted by their duration in descending order
    func sortedSubsteps(for stepId: RecordID) -> [Step] {
        findStepAndReturnAttribute(for: stepId, failValue: []) { step in
            step.sortedSubsteps(reader: databaseReader)
        }
    }
    
    ///mass of all Ingredients and Substeps of a step in a given database
    func totalMass(for stepId: RecordID) -> Double {
        findStepAndReturnAttribute(for: stepId, failValue: 0) { step in
            step.totalMass(reader: databaseReader)
        }
    }
    
    /// the mass of all ingredients and substeps of a step formatted with the right unit
    func totalFormattedMass(for stepId: RecordID, factor: Double = 1) -> String {
        findStepAndReturnAttribute(for: stepId, failValue: "") { step in
            step.totalFormattedMass(reader: databaseReader, factor: factor)
        }
    }
    
    ///temperature for bulk liquids so the step has the right temperature
    func temperature(for ingredient: Ingredient, roomTemp: Double) -> Double {
        let kneadingHeating = Standarts.kneadingHeatingEnabled ? Standarts.kneadingHeating : 0.0
        return findStepAndReturnAttribute(for: ingredient.stepId, failValue: 0) { step in
            (try? step.bulkLiquidTemperature(roomTemp: roomTemp, kneadingHeating: kneadingHeating, databaseReader: databaseReader)) ?? roomTemp
        }
    }
    
    func flourMass(for stepId: RecordID) -> Double {
        findStepAndReturnAttribute(for: stepId, failValue: 0) { step in
            step.flourMass(reader: databaseReader)
        }
    }
    
    func waterMass(for stepId: RecordID) -> Double {
        findStepAndReturnAttribute(for: stepId, failValue: 0) { step in
            step.waterMass(reader: databaseReader)
        }
    }
    
}
