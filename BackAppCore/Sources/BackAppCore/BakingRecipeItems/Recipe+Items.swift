// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import BakingRecipeFoundation
import BakingRecipeStrings
import GRDB

public extension Recipe {
    func nameItem() -> TextFieldItem {
        TextFieldItem(text: name)
    }
    
    func imageItem(appData: BackAppData) -> ImageItem {
        ImageItem(imageData: appData.imageData(for: id))
    }
    
    func amountItem() -> AmountItem {
        AmountItem(text: timesText)
    }
    
    var infoItem: InfoItem {
        InfoItem(text: self.info)
    }
    
    /// an ``InfoStripItem`` with the recipes formatted Values
    /// - Parameter appData: database interfacefor accessing the recipes formatted Values
    func infoStripItem(appData: BackAppData) -> Item {
        InfoStripItem(weighIn: appData.totalFormattedAmount(for: self.id), formattedDuration: appData.totalCompactFormattedDuration(for: self.id), doughYield: appData.formattedTotalDoughYield(for: self.id))
    }

    internal func infoStripItem(db: Database) throws -> InfoStripItem {
        InfoStripItem(weighIn: try self.formattedTotalAmount(db: db), formattedDuration: try self.compactFormattedTotalDuration(db: db), doughYield: try self.formattedTotalDoughYield(db: db))
    }

    internal func stepItems(db: Database) throws -> [StepItem] {
        try self.reoderedSteps(db: db).map { StepItem(step: $0, db: db) }
    }
    
    func stepItems(appData: BackAppData, editing: Bool = false) -> [StepItem] {
        let steps: [Step]
        if editing {
            steps = appData.notSubsteps(for: self.id)
        } else {
            steps = appData.reorderedSteps(for: self.id)
        }
        return steps.map({ StepItem(step: $0)})
    }

    /// items for all steps in right order
    func allReoderedStepItems(appData: BackAppData) -> [StepItem] {
        appData.reorderedSteps(for: self.id).map{ StepItem(step: $0) }
    }
}
