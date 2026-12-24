// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
@testable import BakingRecipeFoundation

/// Fixed ids in tests: `stepId: 1` is always the same UUID.
extension RecordID: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int64) {
        let hex = String(UInt64(bitPattern: value), radix: 16)
        let padded = String(repeating: "0", count: 32 - hex.count) + hex
        var string = ""
        for (index, character) in padded.enumerated() {
            if [8, 12, 16, 20].contains(index) { string.append("-") }
            string.append(character)
        }
        self.init(UUID(uuidString: string)!)
    }
}
