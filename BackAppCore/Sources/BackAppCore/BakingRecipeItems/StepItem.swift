// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import BakingRecipeFoundation
import BakingRecipeStrings
import GRDB

public class StepItem: Item, Decodable {
    public var step: Step

    /// the texts of the step's ingredient and substep rows in the recipe's detail screen,
    /// read with the recipe so the cell doesn't read the database on the main thread; nil if not read
    public var rows: StepRows?

    public init(step: Step) {
        self.step = step
        super.init(id: RowID.record(step.id!, of: Step.self))
    }

    init(step: Step, db: Database) {
        self.step = step
        self.rows = StepRows(step: step, db: db)
        super.init(id: RowID.record(step.id!, of: Step.self))
    }

    private enum CodingKeys: CodingKey {
        case step
    }

    public required init(from decoder: Decoder) throws {
        self.step = try decoder.container(keyedBy: CodingKeys.self).decode(Step.self,forKey: .step)
    }
}

/// The rows below a step's name: its ingredients and substeps, in the recipe's detail screen, the schedule
/// and the editor. The only place that turns a step's ingredients and substeps into the texts of these rows.
public struct StepRows: Sendable, Equatable {

    /// a row of an ingredient or substep
    public struct Row: Sendable, Equatable {
        public var name: String
        /// the water temperature of a bulk liquid, or a substep's end temperature
        public var tempText: String?
        public var amountText: String
    }

    public var ingredients: [Row]
    public var substeps: [Row]
    /// whether the step has an odd number of ingredients, the substep rows continue their alternating colors
    public var hasOddIngredientCount: Bool

    /// Reads the rows in an open database access, e.g. the recipe's observation.
    ///
    /// A value that can't be read shows empty, like the rows did when they read the database themselves,
    /// instead of failing the whole read and ending the observation of the recipe.
    /// - Parameter scaleFactor: scales the amounts, e.g. for more pieces in the schedule
    public init(step: Step, db: Database, scaleFactor: Double = 1) {
        let ingredients = (try? step.ingredients(db: db)) ?? []
        // the same for every bulk liquid of the step, so it is calculated once and only if a row shows it
        var bulkLiquidTempText: String?
        if ingredients.contains(where: { $0.type == .bulkLiquid }) {
            if let temperature = try? step.bulkLiquidTemperature(roomTemp: Standarts.roomTemp,
                                                                kneadingHeating: Standarts.activeKneadingHeating, db: db) {
                bulkLiquidTempText = Measurement(value: temperature, unit: UnitTemperature.celsius).formatted
            } else {
                bulkLiquidTempText = "error"
            }
        }
        self.ingredients = ingredients.map {
            Row(name: $0.formattedName, tempText: $0.type == .bulkLiquid ? bulkLiquidTempText : nil,
                amountText: Ingredient.scaledFormattedAmount($0.mass, with: scaleFactor))
        }
        self.substeps = step.sortedSubsteps(db: db).map { substep in
            Row(name: substep.formattedName, tempText: substep.formattedEndTemp(roomTemp: Standarts.roomTemp),
                amountText: (try? substep.totalMass(db: db)).map { ($0 * scaleFactor).formattedMass } ?? "")
        }
        self.hasOddIngredientCount = ingredients.count % 2 != 0
    }

    /// Reads the rows on their own, for screens that don't read them with the recipe.
    public init(step: Step, reader: DatabaseReader, scaleFactor: Double = 1) {
        self = (try? reader.read { db in StepRows(step: step, db: db, scaleFactor: scaleFactor) })
            ?? StepRows(ingredients: [], substeps: [], hasOddIngredientCount: false)
    }

    private init(ingredients: [Row], substeps: [Row], hasOddIngredientCount: Bool) {
        self.ingredients = ingredients
        self.substeps = substeps
        self.hasOddIngredientCount = hasOddIngredientCount
    }
}
