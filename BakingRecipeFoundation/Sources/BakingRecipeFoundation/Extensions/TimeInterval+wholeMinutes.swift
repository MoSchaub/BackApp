// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

public extension TimeInterval {
    /// the duration in whole minutes, 0 if it is negative or not a number
    ///
    /// `Int(_:)` crashes for values that don't fit, which a duration from an imported file can be,
    /// so this is limited to a value that can also be summed up safely.
    var wholeMinutes: Int {
        let minutes = self / 60
        guard minutes > 0 else { return 0 }
        return Int(Swift.min(minutes, Double(Int32.max)))
    }
}
