// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import SQLiteData

public extension Decimal {
    /// Stores a `Decimal` as REAL, matching the REAL affinity of `Recipe.times`.
    ///
    /// StructuredQueries has no built-in `Decimal` mapping. GRDB binds decimals as text,
    /// which SQLite converts to REAL because of the column's affinity.
    struct DoubleRepresentation: QueryRepresentable, QueryBindable {
        public var queryOutput: Decimal

        public init(queryOutput: Decimal) {
            self.queryOutput = queryOutput
        }

        public init(decoder: inout some QueryDecoder) throws {
            self.init(queryOutput: Decimal(try Double(decoder: &decoder)))
        }

        public var queryBinding: QueryBinding {
            .double(NSDecimalNumber(decimal: queryOutput).doubleValue)
        }
    }
}
