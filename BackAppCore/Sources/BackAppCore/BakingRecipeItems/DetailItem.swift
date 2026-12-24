// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import BakingRecipeFoundation
import BakingRecipeStrings

public class DetailItem: TextItem {
    public var detailLabel: String
    
    public init(id: String? = nil, name: String, detailLabel: String? = nil ) {
        self.detailLabel = detailLabel ?? ""
        super.init(id: id, text: name)
    }
}

/// the row of an ingredient
public class IngredientItem: DetailItem {
    public let ingredientId: RecordID

    public init(ingredientId: RecordID, name: String, detailLabel: String? = nil) {
        self.ingredientId = ingredientId
        super.init(id: RowID.record(ingredientId, of: Ingredient.self), name: name, detailLabel: detailLabel)
    }
}

/// the row of a substep
public class SubstepItem: DetailItem {
    public let stepId: RecordID

    public init(stepId: RecordID, name: String, detailLabel: String? = nil) {
        self.stepId = stepId
        super.init(id: RowID.record(stepId, of: Step.self), name: name, detailLabel: detailLabel)
    }
}

/// A detail item for a fixed row, e. g. "add step" or "temperature".
/// Code should check `role` to tell the rows apart, since `text` is localized.
public class RoleDetailItem<Role: Equatable>: DetailItem {
    public let role: Role

    public init(role: Role, name: String, detailLabel: String? = nil) {
        self.role = role
        super.init(name: name, detailLabel: detailLabel)
    }
}
