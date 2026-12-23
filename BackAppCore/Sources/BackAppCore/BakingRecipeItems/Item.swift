// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import BakingRecipeFoundation

public class Item: Hashable {
    
    /// identifies the row in its table. Rows of records derive it from the record (see `id(for:of:)`),
    /// other rows use a fixed name or a random id.
    public var id: String
    
    public init(id: String? = nil) {
        self.id = id ?? UUID().uuidString
    }

    /// The id of a record's row. It contains the record's type, because records of different types
    /// can have the same id and be shown in one table, e.g. a step's ingredients and substeps.
    static func id<T: BakingRecipeRecord>(for recordId: Int64, of type: T.Type) -> String {
        "\(type)-\(recordId)"
    }
    
    static public func == (lhs: Item, rhs: Item) -> Bool {
        lhs.id == rhs.id
    }
    
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
