// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BackAppCore
import BakingRecipeFoundation
import BakingRecipeStrings
import BackAppCore

extension NSNotification.Name {
    static var editRecipeShouldUpdate = NSNotification.Name.init(rawValue: "editRecipeShouldUpdate")
    static var fieldDoneButtonItemShouldBeDisplayed = NSNotification.Name.init(rawValue: "fieldDoneButtonItemShouldBeDisplayed")
    static var fieldDoneButtonItemShouldBeRemoved = NSNotification.Name.init(rawValue: "fieldDoneButtonItemShouldBeRemoved")
    static var viewDoneButtonItemShouldBeDisplayed = NSNotification.Name.init(rawValue: "viewDoneButtonItemShouldBeDisplayed")
    static var viewDoneButtonItemShouldBeRemoved = NSNotification.Name.init(rawValue: "viewDoneButtonItemShouldBeRemoved")
    static var horizontalSizeClassDidChange = NSNotification.Name.init(rawValue: "horizontalSizeClassDidChange")
}

class EditRecipeDataSource: UITableViewDiffableDataSource<RecipeDetailSection, Item> {

    public var recipeId: RecordID!

    /// database the steps are read from and written to
    public var appData: BackAppData = .shared
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return Strings.name
        case 2: return Strings.quantity
        case 4: return Strings.info
        default: return nil
        }
    }
    
    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        (itemIdentifier(for: indexPath) as? StepItem) != nil
    }
    
    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        if let item = itemIdentifier(for: indexPath) as? StepItem, let step = appData.record(with: item.step.id, of: Step.self), !appData.isSubstep(step) {
            return true
        } else {
            return false
        }
    }
    
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete, let item = itemIdentifier(for: indexPath) as? StepItem {
            var snapshot = self.snapshot()
            snapshot.deleteItems([item])
            apply(snapshot, animatingDifferences: true) {
                try? self.appData.dbWriter.write { db in
                    _ = try Step.deleteOne(db, id: item.step.id)
                }
                // its substeps are steps of their own now, which can change their place
                NotificationCenter.default.post(name: .editRecipeShouldUpdate, object: self)
            }
        }
    }
    
    /// move steps
    /// - NOTE: The controller only offers step rows as drop targets (`targetIndexPathForMoveFromRowAt`),
    /// the guards just keep the table in sync if UIKit still passes an invalid move.
    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        let steps = appData.steps(with: recipeId)
        guard RecipeDetailSection.allCases[destinationIndexPath.section] == .steps,
              destinationIndexPath.row < steps.count,
              sourceIndexPath.row < steps.count else {
            NotificationCenter.default.post(name: .editRecipeShouldUpdate, object: self)
            return
        }

        // refresh the steps once the new order is stored, so substeps follow their superstep
        appData.moveStep(with: recipeId, from: sourceIndexPath.row, to: destinationIndexPath.row) { [weak self] in
            NotificationCenter.default.post(name: .editRecipeShouldUpdate, object: self)
        }
    }
    
}
