// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import BakingRecipeFoundation
import GRDB

public class StepItem: Item, Decodable {
    public var step: Step

    /// the texts of the step's ingredient and substep rows in the recipe's detail screen,
    /// read with the recipe so the cell doesn't read the database on the main thread; nil if not read
    public var rows: StepRows?

    public init(step: Step) {
        self.step = step
        super.init(id: Int(step.id!))
    }

    init(step: Step, db: Database) throws {
        self.step = step
        self.rows = try StepRows(step: step, db: db)
        super.init(id: Int(step.id!))
    }

    private enum CodingKeys: CodingKey {
        case step
    }

    public required init(from decoder: Decoder) throws {
        self.step = try decoder.container(keyedBy: CodingKeys.self).decode(Step.self,forKey: .step)
    }
}

/// the rows below a step's name in the recipe's detail screen
public struct StepRows: Sendable {

    /// a row of an ingredient or substep
    public struct Row: Sendable {
        public var name: String
        /// the water temperature of a bulk liquid, or a substep's end temperature
        public var tempText: String?
        public var amountText: String
    }

    public var ingredients: [Row]
    public var substeps: [Row]
    /// whether the step has an odd number of ingredients, the substep rows continue their alternating colors
    public var hasOddIngredientCount: Bool

    init(step: Step, db: Database) throws {
        let ingredients = try step.ingredients(db: db)
        // the same for every bulk liquid of the step, so it is calculated once and only if a row shows it
        var bulkLiquidTempText: String?
        if ingredients.contains(where: { $0.type == .bulkLiquid }) {
            if let temperature = try? step.bulkLiquidTemperature(roomTemp: Standarts.roomTemp,
                                                                kneadingHeating: Standarts.kneadingHeating, db: db) {
                bulkLiquidTempText = Measurement(value: temperature, unit: UnitTemperature.celsius).formatted
            } else {
                bulkLiquidTempText = "error"
            }
        }
        self.ingredients = ingredients.map {
            Row(name: $0.formattedName, tempText: $0.type == .bulkLiquid ? bulkLiquidTempText : nil,
                amountText: Ingredient.scaledFormattedAmount($0.mass, with: 1))
        }
        self.substeps = try step.sortedSubsteps(db: db).map {
            Row(name: $0.formattedName, tempText: $0.formattedEndTemp(roomTemp: Standarts.roomTemp),
                amountText: try $0.totalMass(db: db).formattedMass)
        }
        self.hasOddIngredientCount = ingredients.count % 2 != 0
    }
}
