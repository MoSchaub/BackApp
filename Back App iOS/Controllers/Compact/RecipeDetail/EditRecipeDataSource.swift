// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BackAppCore
import BakingRecipeFoundation
import BakingRecipeStrings
import BackAppCore

extension NSNotification.Name {
    static let editRecipeShouldUpdate = NSNotification.Name.init(rawValue: "editRecipeShouldUpdate")
    static let fieldDoneButtonItemShouldBeDisplayed = NSNotification.Name.init(rawValue: "fieldDoneButtonItemShouldBeDisplayed")
    static let fieldDoneButtonItemShouldBeRemoved = NSNotification.Name.init(rawValue: "fieldDoneButtonItemShouldBeRemoved")
    static let viewDoneButtonItemShouldBeDisplayed = NSNotification.Name.init(rawValue: "viewDoneButtonItemShouldBeDisplayed")
    static let viewDoneButtonItemShouldBeRemoved = NSNotification.Name.init(rawValue: "viewDoneButtonItemShouldBeRemoved")
    static let horizontalSizeClassDidChange = NSNotification.Name.init(rawValue: "horizontalSizeClassDidChange")
}

class EditRecipeDataSource: UITableViewDiffableDataSource<RecipeDetailSection, Item> {

    public var recipeId: Int64!

    /// database the steps are read from and written to
    public var appData: BackAppData = .shared

    /// the most recent step move; tests await it instead of polling the table
    private(set) var pendingMove: Task<Void, Never>?
    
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
        if let item = itemIdentifier(for: indexPath) as? StepItem, let step = appData.record(with: Int64(item.id), of: Step.self), step.superStepId == nil {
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
                    _ = try Step.deleteOne(db, id: Int64(item.id))
                }
            }
        }
    }
    
    /// move steps
    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        let steps = appData.steps(with: recipeId)
        guard destinationIndexPath.row < steps.count else { reset(tableView: tableView, indexPath: sourceIndexPath); return }
        guard RecipeDetailSection.allCases[destinationIndexPath.section] == .steps  else { reset(tableView: tableView, indexPath: sourceIndexPath); return}
        guard steps.count > sourceIndexPath.row else { reset(tableView: tableView, indexPath: sourceIndexPath); return }

        // UI work stays on the main actor; the database write itself runs off it
        pendingMove = Task { @MainActor in
            do {
                try await appData.moveStep(with: recipeId, from: sourceIndexPath.row, to: destinationIndexPath.row)
                // rebuild the table from the database once the new order is stored (or the move was rejected),
                // so substeps follow their superstep
                NotificationCenter.default.post(name: .editRecipeShouldUpdate, object: self)
            } catch {
                print(error.localizedDescription)
                reset(tableView: tableView, indexPath: sourceIndexPath)
            }
        }
    }
    
}

extension EditRecipeDataSource {
    private func reset(tableView: UITableView, indexPath: IndexPath) {
        var snapshot = self.snapshot()
        snapshot.deleteAllItems()
        self.apply(snapshot, animatingDifferences: false)
        NotificationCenter.default.post(name: .editRecipeShouldUpdate, object: self)
        tableView.scrollToRow(at: indexPath, at: .middle, animated: false)
    }
}
