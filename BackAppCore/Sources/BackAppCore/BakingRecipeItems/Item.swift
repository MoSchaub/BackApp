// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

public class Item: Hashable {
    
    /// identifies the row in its table. Rows of records derive it from the record (see `RowID`),
    /// other rows use a fixed or a random id.
    public var id: String
    
    public init(id: String? = nil) {
        self.id = id ?? UUID().uuidString
    }
    
    static public func == (lhs: Item, rhs: Item) -> Bool {
        lhs.id == rhs.id
    }
    
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
